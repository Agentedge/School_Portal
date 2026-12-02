package com.agentedge.pathshala;

import android.Manifest;
import android.content.Intent;
import android.os.Build;
import android.util.Base64;
import androidx.core.content.ContextCompat;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.PermissionState;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;
import java.io.File;
import java.io.FileInputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONObject;

/** The bridge between the Pathshala screen (JavaScript) and the background recorder. */
@CapacitorPlugin(
    name = "SakhaRecorder",
    permissions = {
        @Permission(alias = "microphone", strings = { Manifest.permission.RECORD_AUDIO }),
        @Permission(alias = "notifications", strings = { "android.permission.POST_NOTIFICATIONS" })
    }
)
public class SakhaRecorderPlugin extends Plugin {

    private boolean micGranted() {
        return getPermissionState("microphone") == PermissionState.GRANTED;
    }

    @PluginMethod
    public void ensurePermission(PluginCall call) {
        if (micGranted()) {
            JSObject r = new JSObject();
            r.put("granted", true);
            call.resolve(r);
            return;
        }
        String[] aliases = Build.VERSION.SDK_INT >= 33
            ? new String[] { "microphone", "notifications" }
            : new String[] { "microphone" };
        requestPermissionForAliases(aliases, call, "permissionResult");
    }

    @PermissionCallback
    private void permissionResult(PluginCall call) {
        JSObject r = new JSObject();
        r.put("granted", micGranted());
        call.resolve(r);
    }

    @PluginMethod
    public void start(PluginCall call) {
        String sessionId = call.getString("sessionId");
        if (sessionId == null || !SakhaStore.SESSION_ID.matcher(sessionId).matches()) {
            call.reject("sessionId is required");
            return;
        }
        if (!micGranted()) {
            call.reject("Microphone permission has not been given");
            return;
        }
        if (SakhaRecorderService.running) {
            call.reject("A recording is already running");
            return;
        }
        try {
            SakhaRecorderService.lastError = null;
            CountDownLatch started = new CountDownLatch(1);
            SakhaRecorderService.startedLatch = started;
            Intent i = new Intent(getContext(), SakhaRecorderService.class);
            i.setAction(SakhaRecorderService.ACTION_START);
            i.putExtra(SakhaRecorderService.EXTRA_SESSION, sessionId);
            ContextCompat.startForegroundService(getContext(), i);
            boolean signalled = started.await(5, TimeUnit.SECONDS);
            if (!signalled || !SakhaRecorderService.running) {
                String why = SakhaRecorderService.lastError;
                call.reject(why != null ? why : "The recorder did not start in time");
                return;
            }
            JSObject r = new JSObject();
            r.put("started", true);
            r.put("startedAt", SakhaRecorderService.startedAt);
            call.resolve(r);
        } catch (Exception e) {
            call.reject("Could not start the recorder: " + e.getMessage());
        }
    }

    @PluginMethod
    public void stop(PluginCall call) {
        String sessionId = SakhaRecorderService.currentSession;
        try {
            if (SakhaRecorderService.running) {
                CountDownLatch stopped = SakhaRecorderService.stoppedLatch;
                Intent i = new Intent(getContext(), SakhaRecorderService.class);
                i.setAction(SakhaRecorderService.ACTION_STOP);
                getContext().startService(i);
                if (!stopped.await(15, TimeUnit.SECONDS)) {
                    call.reject("The recorder did not stop in time");
                    return;
                }
            }
            if (sessionId == null) {
                call.reject("No recording to stop");
                return;
            }
            call.resolve(metaFor(sessionId));
        } catch (Exception e) {
            call.reject("Could not stop the recorder: " + e.getMessage());
        }
    }

    @PluginMethod
    public void getState(PluginCall call) {
        JSObject r = new JSObject();
        r.put("recording", SakhaRecorderService.running);
        r.put("sessionId", SakhaRecorderService.running ? SakhaRecorderService.currentSession : null);
        r.put("startedAt", SakhaRecorderService.startedAt);
        r.put("chunksWritten", SakhaRecorderService.chunksWritten);
        call.resolve(r);
    }

    @PluginMethod
    public void getMeta(PluginCall call) {
        String sessionId = sessionArg(call);
        if (sessionId == null) return;
        call.resolve(metaFor(sessionId));
    }

    @PluginMethod
    public void listChunks(PluginCall call) {
        String sessionId = sessionArg(call);
        if (sessionId == null) return;
        try {
            // Only tidy up leftover .part files when the recorder is not writing this recording.
            if (!(SakhaRecorderService.running && sessionId.equals(SakhaRecorderService.currentSession))) {
                SakhaStore.adoptOrphanParts(getContext(), sessionId);
            }
            File[] files = SakhaStore.dir(getContext(), sessionId).listFiles();
            List<String> names = new ArrayList<>();
            if (files != null) {
                for (File f : files) {
                    if (SakhaStore.CHUNK_NAME.matcher(f.getName()).matches() && f.length() > 0) names.add(f.getName());
                }
            }
            Collections.sort(names);
            JSArray chunks = new JSArray();
            for (String n : names) {
                JSObject c = new JSObject();
                c.put("name", n);
                c.put("bytes", new File(SakhaStore.dir(getContext(), sessionId), n).length());
                chunks.put(c);
            }
            JSObject r = new JSObject();
            r.put("chunks", chunks);
            call.resolve(r);
        } catch (Exception e) {
            call.reject("Could not list the recording: " + e.getMessage());
        }
    }

    @PluginMethod
    public void readChunk(PluginCall call) {
        File f = chunkArg(call);
        if (f == null) return;
        try {
            byte[] buf = new byte[(int) f.length()];
            try (FileInputStream in = new FileInputStream(f)) {
                int at = 0;
                while (at < buf.length) {
                    int n = in.read(buf, at, buf.length - at);
                    if (n < 0) break;
                    at += n;
                }
            }
            JSObject r = new JSObject();
            r.put("data", Base64.encodeToString(buf, Base64.NO_WRAP));
            call.resolve(r);
        } catch (Exception e) {
            call.reject("Could not read the audio: " + e.getMessage());
        }
    }

    @PluginMethod
    public void deleteChunk(PluginCall call) {
        File f = chunkArg(call);
        if (f == null) return;
        //noinspection ResultOfMethodCallIgnored
        f.delete();
        call.resolve();
    }

    @PluginMethod
    public void clearSession(PluginCall call) {
        String sessionId = sessionArg(call);
        if (sessionId == null) return;
        if (SakhaRecorderService.running && sessionId.equals(SakhaRecorderService.currentSession)) {
            call.reject("This recording is still running");
            return;
        }
        SakhaStore.deleteAll(getContext(), sessionId);
        call.resolve();
    }

    private String sessionArg(PluginCall call) {
        String sessionId = call.getString("sessionId");
        if (sessionId == null || !SakhaStore.SESSION_ID.matcher(sessionId).matches()) {
            call.reject("sessionId is required");
            return null;
        }
        return sessionId;
    }

    private File chunkArg(PluginCall call) {
        String sessionId = sessionArg(call);
        if (sessionId == null) return null;
        String name = call.getString("name");
        if (name == null || !SakhaStore.CHUNK_NAME.matcher(name).matches()) {
            call.reject("Bad chunk name");
            return null;
        }
        File f = new File(SakhaStore.dir(getContext(), sessionId), name);
        if (!f.exists()) {
            call.reject("That part of the recording is no longer on this phone");
            return null;
        }
        return f;
    }

    private JSObject metaFor(String sessionId) {
        JSObject r = new JSObject();
        r.put("sessionId", sessionId);
        JSONObject m = SakhaStore.readMeta(getContext(), sessionId);
        r.put("startedAt", m == null ? 0 : m.optLong("startedAt", 0));
        r.put("durationSeconds", m == null ? 0 : m.optDouble("durationSeconds", 0));
        JSONArray gaps = m == null ? null : m.optJSONArray("interruptions");
        r.put("interruptions", gaps == null ? new JSONArray() : gaps);
        return r;
    }
}
