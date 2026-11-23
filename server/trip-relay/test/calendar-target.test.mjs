import assert from "node:assert/strict";
import test from "node:test";
import { COMMAND_ITEM_SCHEMA, shapeCommand, systemPrompt } from "../src/assist.js";
import { SCHEDULE_TARGETS, isCommand } from "../src/validate.js";

const schedule = (extra = {}) => ({ format: "bokki-command", version: 1, id: "c1", action: "addSchedule", title: "회의", start: "2026-11-24T11:00:00+09:00", ...extra });

test("CAL1123A01: addSchedule accepts only the four calendar targets", () => {
  assert.deepEqual(SCHEDULE_TARGETS, ["plan", "google_calendar", "apple_calendar", "calendar"]);
  for (const target of SCHEDULE_TARGETS) assert.equal(isCommand(schedule({ target })), true, target);
  assert.equal(isCommand(schedule()), true, "target은 없어도 된다");
  assert.equal(isCommand(schedule({ target: "outlook" })), false);
  assert.equal(isCommand(schedule({ target: 1 })), false);
});

test("CAL1123A01: the model can emit target (Nova only emits schema fields) and shapeCommand keeps it", () => {
  assert.deepEqual(COMMAND_ITEM_SCHEMA.properties.target.enum, SCHEDULE_TARGETS);
  const shaped = shapeCommand({ action: "addSchedule", title: "회의", start: "2026-11-24T11:00:00+09:00", target: "google_calendar" });
  assert.equal(shaped.target, "google_calendar");
  assert.equal(shapeCommand({ action: "addSchedule", title: "회의", start: "2026-11-24T11:00:00+09:00", target: "outlook" }), null);
});

test("CAL1123A01: the prompt tells the model when to set a calendar target", () => {
  const prompt = systemPrompt({});
  assert.match(prompt, /구글 캘린더 → google_calendar/);
  assert.match(prompt, /plain 일정 추가 has no target/);
});

test("CAL1123A01: the mini chat prompt (/ai/command) carries the same calendar rule", async () => {
  const { commandPrompt } = await import("../src/ai-gateway.js");
  const prompt = commandPrompt({});
  assert.match(prompt, /구글 캘린더 → google_calendar/);
  assert.match(prompt, /Outside calendars/);
});
