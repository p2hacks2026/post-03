import { createHash, createPrivateKey, sign } from "node:crypto";
import { connect } from "node:http2";
import { initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { defineSecret, defineString } from "firebase-functions/params";
import { HttpsError, onCall } from "firebase-functions/v2/https";

initializeApp();

const db = getFirestore();
const apnsKey = defineSecret("WATCH_APNS_PRIVATE_KEY");
const apnsKeyID = defineString("WATCH_APNS_KEY_ID");
const apnsTeamID = defineString("WATCH_APNS_TEAM_ID");
const topic = "jp.p2hacks2026.blink.gonzo.watchkitapp";
const region = "us-central1";
const lifetime = 60;
const leaseMillis = 90 * 24 * 60 * 60 * 1000;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function accountOf(request) {
  if (!request.auth || request.auth.token.firebase?.sign_in_provider === "anonymous") {
    throw new HttpsError("unauthenticated", "Sign in to register a watch or send a rest prompt.");
  }
  return request.auth.uid;
}

function installationKey(installation) {
  return createHash("sha256").update(installation.toLowerCase()).digest("hex");
}

export const registerWatchPush = onCall({ region }, async (request) => {
  const uid = accountOf(request);
  const { installation, token, environment } = request.data ?? {};
  if (typeof installation !== "string" || !uuid.test(installation) ||
      typeof token !== "string" || token.length > 256 ||
      (token !== "" && !/^(?:[0-9a-f]{2})+$/i.test(token)) ||
      !["sandbox", "production"].includes(environment)) {
    throw new HttpsError("invalid-argument", "Invalid Watch registration.");
  }

  const route = db.collection("watchPushRoutes").doc(installationKey(installation));
  if (!token) {
    await db.runTransaction(async (transaction) => {
      const registered = await transaction.get(route);
      if (registered.get("uid") === uid) transaction.delete(route);
    });
  } else {
    // The unguessable installation identifier follows the watch across phone account changes.
    await route.set({
      uid, token: token.toLowerCase(), environment,
      expiresAt: Timestamp.fromMillis(Date.now() + leaseMillis),
    });
  }
  return { registered: Boolean(token) };
});

export const sendWatchRestPrompt = onCall({
  region, secrets: [apnsKey], timeoutSeconds: 15,
}, async (request) => {
  const uid = accountOf(request);
  const { id, sessionID, level, shownAtMillis } = request.data ?? {};
  const shown = Number(shownAtMillis);
  const now = Date.now();
  if (typeof id !== "string" || !uuid.test(id) ||
      typeof sessionID !== "string" || !uuid.test(sessionID) ||
      !["1", "2", "3"].includes(level) ||
      typeof shownAtMillis !== "string" || !Number.isSafeInteger(shown) ||
      shown > now + 10000 || shown + lifetime * 1000 <= now) {
    throw new HttpsError("invalid-argument", "Invalid or expired rest prompt.");
  }

  const routes = await db.collection("watchPushRoutes").where("uid", "==", uid).limit(24).get();
  const targets = new Map();
  for (const route of routes.docs) {
    const { token, environment, expiresAt } = route.data();
    if (typeof token === "string" && expiresAt?.toMillis() > now) {
      targets.set(environment + ":" + token, { token, environment });
    }
  }
  if (!targets.size) return { accepted: 0 };

  const account = db.collection("watchPushDelivery").doc(uid);
  const event = account.collection("watchRestPromptDedup").doc(id.toLowerCase());
  const shouldSend = await db.runTransaction(async (transaction) => {
    const [previous, state] = await Promise.all([transaction.get(event), transaction.get(account)]);
    if (previous.exists) return false;
    if ((state.get("lastSentAt")?.toMillis() ?? 0) > now - 2000) return false;
    transaction.create(event, { expiresAt: Timestamp.fromMillis(now + 86_400_000) });
    transaction.set(account, { lastSentAt: Timestamp.fromMillis(now) });
    return true;
  });
  if (!shouldSend) return { accepted: 0 };

  const title = level === "3" ? "そろそろ休憩しましょう" : "休憩の時間です";
  const expiresAt = Math.floor(shown / 1000) + lifetime;
  const payload = {
    aps: {
      alert: { title, body: "少し画面から目を離しましょう。" },
      sound: "default",
      category: "watch-rest-prompt",
    },
    sessionID,
    shownAtMillis: shown,
    expiresAt,
  };
  const authorization = providerAuthorization();
  const results = await Promise.allSettled([...targets.values()].slice(0, 8).map(
    (target) => sendToWatch(target, authorization, id, expiresAt, payload),
  ));
  const accepted = results.filter((result) => result.status === "fulfilled" && result.value === 200).length;
  if (accepted < results.length) {
    // Never log device tokens, authorization headers, user IDs, or payloads.
    console.warn("Watch push delivery failed", results.map((r) => r.status === "fulfilled" ? r.value : "transport"));
  }
  return { accepted };
});

let cachedProvider;
function providerAuthorization() {
  const issuedAt = Math.floor(Date.now() / 1000);
  if (cachedProvider && issuedAt - cachedProvider.issuedAt < 45 * 60) {
    return cachedProvider.authorization;
  }
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const header = encode({ alg: "ES256", kid: apnsKeyID.value() });
  const claims = encode({ iss: apnsTeamID.value(), iat: issuedAt });
  const unsigned = header + "." + claims;
  const signature = sign("sha256", Buffer.from(unsigned), {
    key: createPrivateKey(apnsKey.value()), dsaEncoding: "ieee-p1363",
  }).toString("base64url");
  const authorization = "bearer " + unsigned + "." + signature;
  cachedProvider = { issuedAt, authorization };
  return authorization;
}

function sendToWatch(target, authorization, id, expiresAt, payload) {
  const host = target.environment === "sandbox"
    ? "https://api.sandbox.push.apple.com"
    : "https://api.push.apple.com";
  return new Promise((resolve, reject) => {
    const client = connect(host);
    let responseStatus;
    const stream = client.request({
      ":method": "POST",
      ":path": "/3/device/" + target.token,
      authorization,
      "apns-topic": topic,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "apns-expiration": String(expiresAt),
      "apns-collapse-id": id.toLowerCase(),
      "content-type": "application/json",
    });
    const timeout = setTimeout(() => {
      client.destroy();
      reject(new Error("APNs timeout"));
    }, 8000);
    const fail = () => {
      clearTimeout(timeout);
      client.destroy();
      reject(new Error("APNs transport failed"));
    };
    client.on("error", fail);
    stream.on("error", fail);
    stream.on("response", (headers) => { responseStatus = headers[":status"]; });
    stream.on("end", () => {
      clearTimeout(timeout);
      client.close();
      resolve(responseStatus);
    });
    stream.resume();
    stream.end(JSON.stringify(payload));
  });
}
