// node build/halls-test.mjs: how the cards of the sections stand on the page.
globalThis.qsTr = text => text;
const { frames, even, days } = await import("../js/halls.mjs");
let bad = 0; const is = (what, ok) => { if (!ok) { bad++; console.log("WRONG", what); } };
for (let width = 320; width < 2600; width += 7) for (const [want, gap] of [[236, 16], [286, 18], [172, 16], [104, 16], [140, 10]]) {
  const f = frames(width, want, gap), end = f.many * f.side + (f.many - 1) * f.gap;
  is(`frames ${width}/${want}: ${end}`, Math.abs(end - width) < f.many && end <= width);
  is(`frames ${width}/${want}: whole`, Number.isInteger(f.side) && Number.isInteger(f.gap) && f.many >= 2);
  is(`frames ${width}/${want}: near ${f.side}`, width < 3 * want || Math.abs(f.side - want) < want * 0.3);
}
is("the last card ends on the line", [1286, 860, 1780].every(width => { const f = frames(width, 236, 16); return f.many * f.side + (f.many - 1) * f.gap === width; }));
is("six in three", even(6, 1286, 236).many === 3 && even(6, 1752, 236).many === 6 && even(6, 500, 236).many === 2 && even(6, 200, 236).many === 1);
is("five in five or one", even(5, 1286, 236).many === 5 || even(5, 1286, 236).many === 1);
const now = new Date(2026, 5, 10, 12).getTime(), day = 86400000, all = [now, now - 3600000, now - 7200000, now - day, now - 3 * day, 0].map(at => ({ at }));
const lines = days(all, 2, now);
is("days", lines.map(one => one.day || one.cards.length).join() === "Сегодня,2,1,Вчера,1,На этой неделе,1,Раньше,1");
console.log(bad ? bad + " wrong" : "halls: all right"); process.exit(bad ? 1 : 0);
