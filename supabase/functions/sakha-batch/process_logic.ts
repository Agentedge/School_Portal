// Pure helpers for the Sakha processing step. No network, no Deno APIs, so they can be
// unit-tested with plain Node.

export type Topic = { id: string; subject: string; chapter_no: number; chapter_name: string; topic: string };
export type Segment = { speaker: "teacher" | "student"; text: string };
export type ModelResult = { language: string; segments: Segment[]; covered: { id: string; confidence: number | null }[] };

// Inline audio must fit in one Gemini request (20 MB including base64 overhead).
export const MAX_AUDIO_BYTES = 14 * 1024 * 1024;

const MIME_BY_EXT: Record<string, string> = {
  aac: "audio/aac", mp3: "audio/mp3", wav: "audio/wav", ogg: "audio/ogg",
  flac: "audio/flac", aiff: "audio/aiff", m4a: "audio/mp4", mp4: "audio/mp4",
};

// Several chunks can only be joined byte-for-byte when they are raw AAC (ADTS) frames,
// which is what the Android recorder writes. A single file may be any supported type.
export function pickMime(names: string[]): { mime: string } | { error: string } {
  if (!names.length) return { error: "No audio was uploaded for this recording." };
  const exts = names.map((n) => (n.split(".").pop() || "").toLowerCase());
  if (names.length === 1) {
    const mime = MIME_BY_EXT[exts[0]];
    return mime ? { mime } : { error: "Audio type ." + exts[0] + " is not supported." };
  }
  if (exts.every((e) => e === "aac")) return { mime: "audio/aac" };
  return { error: "A recording in several parts must be .aac files." };
}

export function sortChunkNames(names: string[]): string[] {
  return [...names].sort((a, b) => a.localeCompare(b, "en", { numeric: true }));
}

export function concatBytes(parts: Uint8Array[]): Uint8Array {
  const total = parts.reduce((n, p) => n + p.length, 0);
  const out = new Uint8Array(total);
  let at = 0;
  for (const p of parts) { out.set(p, at); at += p.length; }
  return out;
}

export function toBase64(bytes: Uint8Array): string {
  let bin = "";
  const step = 0x8000;
  for (let i = 0; i < bytes.length; i += step) {
    bin += String.fromCharCode(...bytes.subarray(i, i + step));
  }
  return btoa(bin);
}

// The model sees short keys (T1, T2, ...) instead of database ids, so it cannot
// mistype an id. keyToId maps them back.
export function buildPrompt(info: { class: string; section: string; subject: string; topics: Topic[] }):
  { prompt: string; keyToId: Record<string, string> } {
  const keyToId: Record<string, string> = {};
  const lines: string[] = [];
  let lastChapter = "";
  info.topics.forEach((t, i) => {
    const key = "T" + (i + 1);
    keyToId[key] = t.id;
    const chapter = t.subject + " - Chapter " + t.chapter_no + ": " + t.chapter_name;
    if (chapter !== lastChapter) { lines.push(""); lines.push(chapter); lastChapter = chapter; }
    lines.push("  " + key + ": " + t.topic);
  });
  const prompt = [
    "You are given the audio recording of one school period.",
    "Class " + info.class + info.section + ", subject: " + info.subject + ", Telangana state (SCERT) syllabus.",
    "The teacher mostly speaks English and may switch into Telugu or Hindi. Students may also speak.",
    "",
    "Do two things and answer in JSON only.",
    "",
    "1. TRANSCRIPT. Write what was said as a list of segments in order.",
    "   - speaker is \"teacher\" or \"student\". Do not try to tell students apart.",
    "   - Never write a student's name. Replace any student name with [student].",
    "   - Write each language in its own script (Telugu in Telugu script, Hindi in Devanagari).",
    "   - Where the audio is unclear write [unclear]. Do not guess words you cannot hear.",
    "   - Leave out long silences and noise.",
    "",
    "2. TOPICS COVERED. From the topic list below, pick only the topics that were actually",
    "   taught in this recording: explained, worked through, or practised.",
    "   - A topic that is only named in passing does not count.",
    "   - Use only keys from the list. If nothing on the list was taught, return an empty list.",
    "   - confidence is a number from 0 to 1 for how sure you are.",
    "",
    "Also give \"language\": the main language or languages spoken, e.g. \"en\", \"te\", \"en+te\", \"hi\".",
    "",
    "TOPIC LIST",
    ...lines,
  ].join("\n");
  return { prompt, keyToId };
}

export const RESPONSE_SCHEMA = {
  type: "OBJECT",
  properties: {
    language: { type: "STRING" },
    segments: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: { speaker: { type: "STRING", enum: ["teacher", "student"] }, text: { type: "STRING" } },
        required: ["speaker", "text"],
      },
    },
    covered: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: { key: { type: "STRING" }, confidence: { type: "NUMBER" } },
        required: ["key"],
      },
    },
  },
  required: ["language", "segments", "covered"],
};

// Turns the model's text into a checked result. Throws with a plain message if the
// text is not usable, so the recording is marked failed instead of storing rubbish.
export function parseModelJson(text: string, keyToId: Record<string, string>): ModelResult {
  let raw = String(text || "").trim();
  if (raw.startsWith("```")) raw = raw.replace(/^```[a-zA-Z]*\s*/, "").replace(/```\s*$/, "").trim();
  let obj: any;
  try { obj = JSON.parse(raw); } catch (e) {
    throw new Error("The model reply was not valid JSON (it may have been cut off).");
  }
  if (!obj || typeof obj !== "object" || !Array.isArray(obj.segments) || !Array.isArray(obj.covered)) {
    throw new Error("The model reply is missing the transcript or the topic list.");
  }
  const segments: Segment[] = [];
  for (const s of obj.segments) {
    const t = s && typeof s.text === "string" ? s.text.trim() : "";
    if (!t) continue;
    segments.push({ speaker: s.speaker === "student" ? "student" : "teacher", text: t });
  }
  const seen = new Set<string>();
  const covered: { id: string; confidence: number | null }[] = [];
  for (const c of obj.covered) {
    const key = c && typeof c.key === "string" ? c.key.trim().toUpperCase() : "";
    const id = keyToId[key];
    if (!id || seen.has(id)) continue;
    seen.add(id);
    const conf = typeof c.confidence === "number" && isFinite(c.confidence)
      ? Math.min(1, Math.max(0, c.confidence)) : null;
    covered.push({ id, confidence: conf });
  }
  return { language: typeof obj.language === "string" ? obj.language.slice(0, 20) : "", segments, covered };
}

export function transcriptText(segments: Segment[]): string {
  return segments.map((s) => (s.speaker === "student" ? "Student: " : "Teacher: ") + s.text).join("\n");
}

// Pulls the text out of a Gemini generateContent reply, or explains why there is none.
export function extractGeminiText(reply: any): string {
  const cand = reply && reply.candidates && reply.candidates[0];
  if (!cand) {
    const why = reply && reply.promptFeedback && reply.promptFeedback.blockReason;
    throw new Error(why ? "The model declined the audio (" + why + ")." : "The model returned no answer.");
  }
  const parts = (cand.content && cand.content.parts) || [];
  const text = parts.filter((p: any) => typeof p.text === "string" && !p.thought).map((p: any) => p.text).join("");
  if (!text) throw new Error("The model returned an empty answer (" + (cand.finishReason || "no reason given") + ").");
  if (cand.finishReason === "MAX_TOKENS") throw new Error("The transcript was cut off because the period is too long for one pass.");
  return text;
}
