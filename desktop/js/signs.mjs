// How a sign answers the pointer: [turn, right, down, growth]. All of them simply come a little nearer; only those whose key
// moves something show which way it moves. One table for all the icons of the program.
const gestures = {
  next: [0, 2, 0, 0.03], right: [0, 2, 0, 0], skip: [0, 2, 0, 0], after: [0, 2, 0, 0], back: [0, -2, 0, 0.03], left: [0, -2, 0, 0],
  loop: [90, 0, 0, 0], convert: [90, 0, 0, 0], gear: [45, 0, 0, 0], plus: [90, 0, 0, 0], close: [90, 0, 0, 0], load: [0, 0, 1.6, 0],
  heart: [0, 0, 0, 0.14], loved: [0, 0, 0, 0.14]
};
const still = [0, 0, 0, 0], usual = [0, 0, 0, 0.08];
export function gesture(name, moved) { return moved ? gestures[name.replace(/^s-|-[01]$/g, "")] ?? usual : still; }
