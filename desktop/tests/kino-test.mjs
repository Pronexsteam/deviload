import assert from "node:assert/strict";
const K = await import("../js/kino.mjs"), DAY = 86400000, now = 1.8e12;
const v = (id, title, channelId, more) => Object.assign({ kind: "video", id, title, channelId, channel: channelId, seconds: 600, views: "10 тыс. просмотров", when: "3 дня назад", live: false }, more);
assert.deepEqual(K.link("https://youtu.be/abcdefghijk?t=1m5s"), { kind: "video", id: "abcdefghijk", list: "", at: 65 });
assert.deepEqual(K.link("https://www.youtube.com/watch?v=abcdefghijk&list=RDabc"), { kind: "video", id: "abcdefghijk", list: "", at: 0 });
assert.equal(K.link("https://www.youtube.com/playlist?list=PLabc").kind, "list");
assert.deepEqual([K.link("youtube.com/@Some.Name/videos").id, K.link("https://www.youtube.com/channel/UCabc").id, K.link("https://evil.example/youtu.be/abcdefghijk"), K.link("котики")], ["https://www.youtube.com/@Some.Name", "UCabc", null, null]);
assert.deepEqual(["3 дня назад", "5 минут назад", "2 месяца назад", "1 год назад", "4 weeks ago", "2 months ago", "30 minutes ago", "11 лет назад", ""].map(one => { const d = K.age(one); return d === null ? null : +d.toFixed(5) }), [3, 0.00347, 60, 365, 28, 60, 0.02083, 4015, null]);
assert.deepEqual(["2,6 млн просмотров", "370 тыс. просмотров", "1 204 просмотра", "1.2M views", "1,234 views", "Нет просмотров"].map(K.views), [2600000, 370000, 1204, 1200000, 1234, 0]);
// Taste
const past = [{ item: v("space000001", "Чёрные дыры и космос", "UCspace"), seconds: 600, spent: 600, when: now - DAY, times: 1 }, { item: v("space000002", "Космос: рождение звёзд", "UCspace"), seconds: 600, spent: 550, when: now - 2 * DAY, times: 1 }, { item: v("cats0000001", "Смешные котики", "UCcats"), seconds: 600, spent: 10, when: now - DAY, times: 1 }];
const mind = K.taste(past, [], {}, now);
assert.ok(mind.channels.get("UCspace") > 0.5 && mind.channels.get("UCcats") < 0);
assert.ok(K.fit(v("x", "Тайны космоса", "UCother"), mind) > K.fit(v("y", "Котики снова", "UCother"), mind));
assert.deepEqual(K.seeds(past, now, 5).map(one => one.id), ["space000001", "space000002"]);
const about = { now, watched: new Map([["space000001", { part: 1, when: now - DAY }]]), shown: { tired000001: 5 }, nope: { ids: ["never000001"], channels: ["UCbad"] } };
const near = [v("space000001", "Чёрные дыры", "UCspace"), v("never000001", "Космос", "UCz"), v("bad00000001", "Космос", "UCbad"), v("tired000001", "Космос вокруг", "UCq"), v("good0000001", "Космос рядом", "UCw"), ...Array.from({ length: 12 }, (_, n) => v("space1000" + String(n).padStart(2, "0"), "Космос часть " + n, "UCspace"))];
const other = [v("good0000001", "Космос рядом", "UCw"), v("odd00000001", "Как пекут хлеб", "UCbread", { views: "5 млн просмотров" })];
const got = K.advise([{ items: near, worth: 1, why: "like", title: "Чёрные дыры", id: "a" }, { items: other, worth: 0.8, why: "like", title: "Рождение звёзд", id: "b" }], mind, about, 12), ids = got.map(one => one.id);
assert.ok(!ids.includes("space000001") && !ids.includes("never000001") && !ids.includes("bad00000001"));
assert.ok(ids.includes("odd00000001") && ids.indexOf("good0000001") < 3, ids.join());
assert.ok(got.slice(0, 5).filter(one => one.channelId === "UCspace").length <= 4 && got.every(one => one.reason));
assert.deepEqual(K.advise([], mind, about, 5), []);
assert.deepEqual(K.fresh([[v("a", "A", "1", { when: "5 дней назад" }), v("b", "B", "1", { when: "1 год назад" })], [v("c", "C", "2", { when: "2 часа назад" })]], 14, 9).map(one => one.id), ["c", "a"]);
// Next
assert.ok(K.follows("Курс Blender. Урок 3", "Курс Blender. Урок 4") && K.follows("Сага: серия 9 — Начало", "Сага: серия 10 — Конец") && !K.follows("Урок 3", "Урок 5") && !K.follows("Топ 10 игр", "Топ 11 машин другое #1") && !K.follows("Просто", "Просто"));
assert.equal(K.after(v("n", "Сага серия 1", "C"), [v("p", "Другое", "Q"), v("q", "Сага серия 2", "C")], mind, about)[0].id, "q");
// Quality
const levels = [{ level: 2160, rate: 25e6 }, { level: 1440, rate: 12e6 }, { level: 1080, rate: 5e6 }, { level: 720, rate: 2.5e6 }, { level: 360, rate: 6e5 }];
assert.deepEqual([K.level(levels, 800, 0, 9e6), K.level(levels, 1050, 0, 9e6), K.level(levels, 2160, 0, 9e6), K.level(levels, 2160, 0, 1e6), K.level(levels, 300, 720, 0), K.level(levels, 2160, 0, 9e6, 720), K.level(levels, 1080, 0, 1e4), K.level([], 1080, 0, 0)], [1080, 1080, 2160, 1080, 720, 720, 360, 0]);
const state = { stalls: [now - 1000, now - 5000], held: 0, since: now - 9e4, calm: 6e4, most: 0 };
assert.equal(K.steer(state, now, 50, true), "down"); state.stalls = []; assert.equal(K.steer(state, now, 50, true), ""); state.most = 720; assert.equal(K.steer(state, now, 50, true), "up"); assert.equal(K.steer(state, now, 5, true), "");
// The line
const board = { url: "https://i.ytimg.com/sb/x/M$M.jpg", wide: 160, tall: 90, count: 100, every: 10000, columns: 5, rows: 5 };
assert.deepEqual(K.still([board], 275, 1000), { url: "https://i.ytimg.com/sb/x/M1.jpg", x: 320, y: 0, wide: 160, tall: 90, across: 800 });
assert.equal(K.still([], 5, 10), null); assert.equal(K.chapterAt([{ at: 0 }, { at: 60 }], 59.99), 1); assert.equal(K.chapterAt([], 5), -1);
assert.equal(K.inserts({ duration: 100, segments: [{ start: 5, end: 20, category: "sponsor" }, { start: 30, end: 50, category: "music_offtopic" }] }, 101).length, 1); assert.equal(K.inserts({ duration: 100, segments: [{ start: 5, end: 20 }] }, 300).length, 0);
const parts = [{ at: 0, title: "Начало" }, { at: 60, title: "Реклама: кофе" }, { at: 100, title: "Реклама 90-х годов" }, { at: 200, title: "Sponsor" }, { at: 230, title: "Ad astra" }, { at: 300, title: "Реклама" }];
assert.deepEqual(K.inserts(null, 900, parts), [{ start: 60, end: 100, own: false }, { start: 200, end: 230, own: false }]);
assert.deepEqual(K.inserts({ duration: 900, segments: [{ start: 90, end: 110, category: "selfpromo" }, { start: 500, end: 503, category: "interaction" }] }, 900, parts), [{ start: 60, end: 110, own: false }, { start: 200, end: 230, own: false }, { start: 500, end: 503, own: true }]);
assert.deepEqual(K.inserts(null, 0, parts), []);
assert.ok(K.peak(Array.from({ length: 100 }, (_, n) => n === 50 ? 1 : 0.1), 1000) === 498 && K.peak([], 10) === null);
// Kept
let kept = K.remember([], v("a", "A", "1"), 100, 100, now); kept = K.remember(kept, v("a", "A", "1"), 50, 150, now + DAY); assert.deepEqual([kept.length, kept[0].spent, kept[0].at, kept[0].times], [1, 150, 150, 2]);
assert.equal(K.begun(kept, now + DAY).length, 1); assert.equal(K.begun(K.remember([], v("a", "A", "1"), 590, 590, now), now).length, 0);
assert.equal(K.linked("a <b> 1:05 https://x.y/z."), "a &lt;b&gt; <a href=\"at:65\">1:05</a> <a href=\"https://x.y/z\">https://x.y/z</a>.");
// Nothing local
const sintel = v("s", "Sintel - Open Movie", "UCb"), say = title => v("x", title, "UCother");
assert.equal(K.tongue("Sintel - Open Movie") + K.tongue("Космос 4K"), "enru");
assert.deepEqual(["ანიმაციური ფილმი", "США запретили ВСУ наступать", "الرجل العنكبوت Spider-Man Rescue batman vs iron man", "Trump and Putin talk"].map(one => K.belongs(say(one), sintel)), [false, false, false, false]);
assert.ok(K.belongs(say("Spring - Blender Open Movie"), sintel) && K.belongs(say("Cosmic Light"), v("k", "Космос", "UCk")) && K.belongs(say("История Земли"), v("k", "Космос", "UCk")));
assert.ok(!K.belongs(say("Новый удар ВСУ по мосту"), v("k", "Космос", "UCk")) && K.belongs(say("Новости дня"), v("k", "Удар по Ирану", "UCk")) && K.belongs(v("x", "Новости", "UCmy"), sintel, new Set(["UCmy"])));
assert.deepEqual(K.near(sintel, [Object.assign(say("Spring"), { views: "6.2M views", when: "3 weeks ago" }), Object.assign(say("Live"), { views: "13K watching", when: "" })]).map(one => one.views + one.when), ["6,2 млн просмотров3 недели назад", "Зрителей: 13 тыс."]);
for (const bad of ["Пока муж был на ВАХТЕ — жена продала КВАРТИРУ и ушла к НАЧАЛЬНИКУ", "ЛЕКЦИЯ ДЛЯ СНА ТОП 500 необычных фактов", "Billionaire's wife cheated and got pregnant"]) assert.ok(K.cheap({ title: bad }), bad);
for (const good of ["Почему вода — самое загадочное вещество на Земле?", "ДИКАЯ АЛЯСКА | Высшие хищники", "Miyazaki: The Wind Rises", "Daft Punk - Alive 2007 (Full Show)", "My wife tries my first bike"]) assert.ok(!K.cheap({ title: good }), good);
const kex = n => ({ kind: "video", id: "k" + n, title: "Live " + n, channel: "KEXP", views: "20 тыс. просмотров" });
assert.equal(K.made([1, 2, 3, 4].map(kex).concat([{ title: "Other", channel: "X", views: "5 млн" }]), "KEXP").length, 4);
assert.equal(K.made([kex(1), { title: "Other", channel: "X", views: "5 млн просмотров" }], "KEXP").length, 1);
assert.ok(K.maker(K.TOPICS[0][0], 0) && K.maker(K.TOPICS[9][0], 7));
console.log("kino ok");
// What was looked for
{ let all = []; for (const one of ["Eminem", "  boxing   highlights ", "https://youtu.be/abcdefghijk", "eminem", ""]) all = K.noted(all, one, now + all.length);
assert.deepEqual(all.map(one => one.text), ["eminem", "boxing highlights"]);
const past = ["mans not hot", "hot wheels", "cats", "shots", "hotel", "hot pot"];
assert.deepEqual(K.hints(past, ["x"], ""), past);
assert.deepEqual(K.hints(past, ["Hot Wheels", "hot dog", "hotline"], "hot"), ["mans not hot", "hot wheels", "hotel", "hot dog", "hotline"]);
assert.deepEqual(K.hints([], null, "hot"), []);
assert.deepEqual(K.wishes([{ text: "a", when: now }, { text: "b", when: now - 9 * DAY }], now, 3), [{ text: "a", worth: 0.9 }]);
// A search leads the taste, its finds are named by it, and the last storefront keeps its own words.
const wanted = K.taste([], [], {}, now, [{ text: "космос", when: now }]); assert.ok(K.fit(v("x", "Тайны космоса", "U"), wanted) > 0);
const laid = K.advise([{ items: [v("a0000000001", "Тайны космоса", "U1")], worth: 0.9, why: "wish", title: "космос", id: "q:космос" }, { items: [v("b0000000001", "Хлеб", "U2", { reason: "Природа" })], worth: 1, why: "kept", title: "", id: "kept" }], wanted, { now, watched: new Map(), shown: {}, nope: {} }, 9);
assert.equal(laid[0].id, "a0000000001"); assert.ok(laid[0].reason.includes("космос") && laid[1].reason === "Природа"); }
