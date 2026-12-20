.pragma library

// the palette Theme.nvim() writes to ~/.config/demonshot/nvim.json for
// config/nvim/colors/galaga.lua. Pure; tests/test_nvim.mjs

// mono is the nothing palette: no source picked, or wallpaper with no
// tones to take colour from (Theme.make falls back to the same greys).
// The scheme then tells syntax apart by weight and grey level instead
// of colouring it from the ansi set.
function isMono(paint, toneCount) {
    return paint === "" || (paint === "wall" && !toneCount);
}

// o: { mono, light, bg, s1, s2, s3, mute, grey, fg, ink, accent, red,
// ansi } with colours already "#hex" strings. Custom colours are folded
// into the palette before this, so they reach Neovim too.
function palette(o) {
    return {
        mono: !!o.mono,
        light: !!o.light,
        bg: o.bg, s1: o.s1, s2: o.s2, s3: o.s3, mute: o.mute,
        grey: o.grey, fg: o.fg, ink: o.ink, accent: o.accent, red: o.red,
        ansi: (o.ansi || []).slice(0, 16)
    };
}
