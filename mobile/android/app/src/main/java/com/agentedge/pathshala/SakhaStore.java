package com.agentedge.pathshala;

import android.content.Context;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.regex.Pattern;
import org.json.JSONArray;
import org.json.JSONObject;

/** Where a recording lives on the phone until it is uploaded: files/sakha/<session id>/ */
final class SakhaStore {
    static final Pattern SESSION_ID = Pattern.compile("^[0-9a-fA-F-]{36}$");
    static final Pattern CHUNK_NAME = Pattern.compile("^chunk-\\d{4,6}\\.aac$");
    private static final String META = "meta.json";

    private SakhaStore() {}

    static File dir(Context ctx, String sessionId) {
        if (sessionId == null || !SESSION_ID.matcher(sessionId).matches()) {
            throw new IllegalArgumentException("Bad session id");
        }
        return new File(new File(ctx.getFilesDir(), "sakha"), sessionId);
    }

    static String chunkName(int index) {
        return String.format(java.util.Locale.US, "chunk-%04d.aac", index);
    }

    static void writeMeta(Context ctx, String sessionId, long startedAt, double durationSeconds,
                          JSONArray interruptions, boolean finished) {
        try {
            JSONObject o = new JSONObject();
            o.put("sessionId", sessionId);
            o.put("startedAt", startedAt);
            o.put("durationSeconds", durationSeconds);
            o.put("interruptions", interruptions == null ? new JSONArray() : interruptions);
            o.put("finished", finished);
            File d = dir(ctx, sessionId);
            if (!d.exists() && !d.mkdirs()) return;
            File tmp = new File(d, META + ".tmp");
            try (FileOutputStream out = new FileOutputStream(tmp)) {
                out.write(o.toString().getBytes(StandardCharsets.UTF_8));
            }
            //noinspection ResultOfMethodCallIgnored
            tmp.renameTo(new File(d, META));
        } catch (Exception e) {
            android.util.Log.e("Sakha", "writeMeta failed", e);
        }
    }

    static JSONObject readMeta(Context ctx, String sessionId) {
        try {
            File f = new File(dir(ctx, sessionId), META);
            if (!f.exists()) return null;
            byte[] buf = new byte[(int) f.length()];
            try (FileInputStream in = new FileInputStream(f)) {
                int at = 0;
                while (at < buf.length) {
                    int n = in.read(buf, at, buf.length - at);
                    if (n < 0) break;
                    at += n;
                }
            }
            return new JSONObject(new String(buf, StandardCharsets.UTF_8));
        } catch (Exception e) {
            android.util.Log.e("Sakha", "readMeta failed", e);
            return null;
        }
    }

    /** A chunk still named .part after the recorder died is complete enough to keep: ADTS frames stand alone. */
    static void adoptOrphanParts(Context ctx, String sessionId) {
        File d = dir(ctx, sessionId);
        File[] files = d.listFiles();
        if (files == null) return;
        for (File f : files) {
            String n = f.getName();
            if (!n.endsWith(".aac.part")) continue;
            if (f.length() == 0) {
                //noinspection ResultOfMethodCallIgnored
                f.delete();
            } else {
                //noinspection ResultOfMethodCallIgnored
                f.renameTo(new File(d, n.substring(0, n.length() - ".part".length())));
            }
        }
    }

    static void deleteAll(Context ctx, String sessionId) {
        File d = dir(ctx, sessionId);
        File[] files = d.listFiles();
        if (files != null) {
            for (File f : files) {
                //noinspection ResultOfMethodCallIgnored
                f.delete();
            }
        }
        //noinspection ResultOfMethodCallIgnored
        d.delete();
    }
}
