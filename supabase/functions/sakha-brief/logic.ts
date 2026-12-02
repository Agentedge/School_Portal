// Pure helpers for Sakha talking points. No network, no Deno APIs.

export type TopicContext = {
  id: string; class: number | string; subject: string; chapter_no: number; chapter_name: string;
  topic: string; other_topics_in_chapter?: string[];
};
export type Brief = { points: string[]; example: string; questions: string[]; mistake: string };

export function buildBriefPrompt(topics: TopicContext[]): { prompt: string; keyToId: Record<string, string> } {
  const keyToId: Record<string, string> = {};
  const lines: string[] = [];
  topics.forEach((t, i) => {
    const key = "K" + (i + 1);
    keyToId[key] = t.id;
    lines.push(key + ": Class " + t.class + " " + t.subject + ", Chapter " + t.chapter_no + " \"" + t.chapter_name + "\" - " + t.topic);
    const others = (t.other_topics_in_chapter || []).slice(0, 12);
    if (others.length) lines.push("    (other topics in this chapter, for scope only: " + others.join("; ") + ")");
  });
  const prompt = [
    "You are helping a school teacher in Telangana, India get ready for a class.",
    "The school follows the Telangana state (SCERT) syllabus. For each topic below, write short",
    "talking points she can glance at just before the period. Answer in JSON only.",
    "",
    "For each topic give:",
    "- points: 3 to 5 key points, one short sentence each, in the order she should teach them.",
    "- example: one everyday example a student of that class in Telangana would recognise.",
    "- questions: 2 or 3 questions to ask the class, from easy to harder.",
    "- mistake: one mistake students commonly make on this topic.",
    "",
    "Rules:",
    "- Plain English a teacher can say aloud. Stay at the level of the class named.",
    "- Do not mention page numbers, figure numbers, exercise numbers or quote the textbook.",
    "- If a topic name is too vague to be sure what it covers, keep to what is certainly part of it.",
    "- Use the key exactly as given.",
    "",
    "TOPICS",
    ...lines,
  ].join("\n");
  return { prompt, keyToId };
}

export const BRIEF_SCHEMA = {
  type: "OBJECT",
  properties: {
    topics: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          key: { type: "STRING" },
          points: { type: "ARRAY", items: { type: "STRING" } },
          example: { type: "STRING" },
          questions: { type: "ARRAY", items: { type: "STRING" } },
          mistake: { type: "STRING" },
        },
        required: ["key", "points", "example", "questions", "mistake"],
      },
    },
  },
  required: ["topics"],
};

function cleanList(v: unknown, max: number): string[] {
  if (!Array.isArray(v)) return [];
  return v.filter((x) => typeof x === "string").map((x) => (x as string).trim()).filter(Boolean)
    .slice(0, max).map((x) => x.slice(0, 400));
}
function cleanText(v: unknown): string {
  return typeof v === "string" ? v.trim().slice(0, 600) : "";
}

// Returns only briefs that are usable (at least one key point) and belong to a known key.
export function parseBriefs(text: string, keyToId: Record<string, string>): Record<string, Brief> {
  let raw = String(text || "").trim();
  if (raw.startsWith("```")) raw = raw.replace(/^```[a-zA-Z]*\s*/, "").replace(/```\s*$/, "").trim();
  let obj: any;
  try { obj = JSON.parse(raw); } catch (e) {
    throw new Error("The model reply was not valid JSON.");
  }
  const list = obj && Array.isArray(obj.topics) ? obj.topics : null;
  if (!list) throw new Error("The model reply has no topics.");
  const out: Record<string, Brief> = {};
  for (const t of list) {
    const key = t && typeof t.key === "string" ? t.key.trim().toUpperCase() : "";
    const id = keyToId[key];
    if (!id || out[id]) continue;
    const points = cleanList(t.points, 5);
    if (!points.length) continue;
    out[id] = { points, example: cleanText(t.example), questions: cleanList(t.questions, 3), mistake: cleanText(t.mistake) };
  }
  return out;
}
