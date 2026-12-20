.pragma library
// What a fire() captures, or null for "stay aiming". No selection is not
// a full-screen shot: region/text/qr with a <=2px frame and window with
// nothing hovered capture nothing. Screen is full by definition; record
// is full only on an explicit fire (Enter / the shot key again), never
// on a stray click. The pick is clamped to the stage so a drag past the
// edge or a half-off-screen window hands no negative geometry onward.
function resolve(mode, explicit, sel, stageW, stageH) {
    var x0 = Math.max(0, sel.x), y0 = Math.max(0, sel.y);
    var x1 = Math.min(stageW, sel.x + sel.width);
    var y1 = Math.min(stageH, sel.y + sel.height);
    var picked = { x: x0, y: y0, width: Math.max(0, x1 - x0), height: Math.max(0, y1 - y0) };
    var none = sel.width <= 2 && sel.height <= 2;
    if (mode === 2) return { x: 0, y: 0, width: stageW, height: stageH };
    if (mode === 3 && none)
        return explicit ? { x: 0, y: 0, width: stageW, height: stageH } : null;
    if (picked.width <= 2 || picked.height <= 2) return null;
    return picked;
}
