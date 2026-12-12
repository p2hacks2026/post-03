// Browser Canvas renderer. Slots follow reading order in the two-column grid.
export async function renderRecordCard(canvas, { date, imageURL, slots, sample = false }) {
    const character = new Image();
    character.crossOrigin = "anonymous";
    character.src = imageURL;
    await character.decode();

    canvas.width = 1200;
    canvas.height = 630;
    const context = canvas.getContext("2d");
    context.fillStyle = "#f5f3f8";
    context.fillRect(0, 0, canvas.width, canvas.height);

    function panel(x, y, width, height, radius, fill) {
        context.beginPath();
        context.roundRect(x, y, width, height, radius);
        context.fillStyle = fill;
        context.fill();
    }

    function text(value, x, y, size, weight, color, width) {
        context.font = `${weight} ${size}px system-ui, sans-serif`;
        context.fillStyle = color;
        context.fillText(value, x, y, width);
    }

    panel(30, 30, 1140, 570, 48, "#fff");
    panel(86, 80, 372, 380, 52, "#eee6fb");
    context.save();
    context.clip();
    const scale = 496 / Math.max(character.naturalWidth, character.naturalHeight);
    const width = character.naturalWidth * scale;
    const height = character.naturalHeight * scale;
    context.drawImage(character, 272 - width / 2, 80, width, height);
    context.restore();

    for (const [index, slot] of slots.slice(0, 4).entries()) {
        if (!slot) continue;
        const x = 518 + (index % 2) * 310;
        const y = 102 + Math.floor(index / 2) * 174;
        panel(x, y, 286, 156, 30, "#f6f4f9");
        text(slot.label, x + 28, y + 46, 26, 500, "#696175", 230);
        text(slot.value, x + 28, y + 108, 42, 650, "#2b2437", 230);
    }

    context.fillStyle = "#eee6fb";
    context.fillRect(86, 493, 1028, 2);
    text(date, 86, 551, 30, 600, "#2b2437", 370);
    if (sample) text("サンプル", 474, 551, 23, 400, "#696175", 160);
    text("blink", 1010, 551, 34, 650, "#2b2437", 104);
}
