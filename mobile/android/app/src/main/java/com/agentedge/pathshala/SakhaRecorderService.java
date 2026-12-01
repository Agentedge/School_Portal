package com.agentedge.pathshala;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.AudioRecordingConfiguration;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.media.MediaRecorder;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;
import android.util.Log;
import androidx.core.app.NotificationCompat;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.ByteBuffer;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Records the class in the background, with the screen locked, as raw AAC (ADTS) in
 * one-minute files. ADTS frames stand on their own, so the files can be joined
 * byte-for-byte later and a crash loses at most the frame being written.
 */
public class SakhaRecorderService extends Service {
    static final String ACTION_START = "com.agentedge.pathshala.SAKHA_START";
    static final String ACTION_STOP = "com.agentedge.pathshala.SAKHA_STOP";
    static final String EXTRA_SESSION = "sessionId";

    private static final String TAG = "Sakha";
    private static final String CHANNEL = "sakha_recording";
    private static final int NOTIFICATION_ID = 4101;
    private static final int SAMPLE_RATE = 16000;
    private static final int BIT_RATE = 24000;
    private static final long CHUNK_SAMPLES = 60L * SAMPLE_RATE;

    // Read by the plugin.
    static volatile boolean running = false;
    static volatile String currentSession = null;
    static volatile long startedAt = 0;
    static volatile int chunksWritten = 0;
    static volatile String lastError = null;
    static volatile CountDownLatch startedLatch = new CountDownLatch(1);
    static volatile CountDownLatch stoppedLatch = new CountDownLatch(0);

    private volatile boolean stopRequested = false;
    private Thread worker;
    private PowerManager.WakeLock wakeLock;
    private AudioManager.AudioRecordingCallback recordingCallback;

    private final Object gapLock = new Object();
    private final JSONArray interruptions = new JSONArray();
    private long silencedSince = 0;

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        String action = intent == null ? null : intent.getAction();
        if (ACTION_STOP.equals(action)) {
            stopRequested = true;
            if (worker == null) stopSelf();
            return START_NOT_STICKY;
        }
        if (!ACTION_START.equals(action) || worker != null) return START_NOT_STICKY;

        final String sessionId = intent.getStringExtra(EXTRA_SESSION);
        try {
            Notification n = buildNotification();
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE);
            } else {
                startForeground(NOTIFICATION_ID, n);
            }
        } catch (Exception e) {
            Log.e(TAG, "startForeground failed", e);
            lastError = "Android did not allow background recording: " + e.getMessage();
            startedLatch.countDown();
            stopSelf();
            return START_NOT_STICKY;
        }

        stopRequested = false;
        stoppedLatch = new CountDownLatch(1);
        worker = new Thread(() -> record(sessionId), "sakha-recorder");
        worker.start();
        return START_NOT_STICKY;
    }

    private Notification buildNotification() {
        NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null) {
            NotificationChannel ch = new NotificationChannel(CHANNEL, "Class recording", NotificationManager.IMPORTANCE_LOW);
            ch.setDescription("Shown while Sakha is recording a class");
            nm.createNotificationChannel(ch);
        }
        Intent open = new Intent(this, MainActivity.class);
        open.setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent pi = PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        return new NotificationCompat.Builder(this, CHANNEL)
            .setContentTitle("Sakha is recording this class")
            .setContentText("Open Pathshala to stop the recording.")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)
            .setContentIntent(pi)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build();
    }

    private void record(String sessionId) {
        AudioRecord recorder = null;
        MediaCodec codec = null;
        FileOutputStream out = null;
        File dir;
        File part = null;
        long totalSamples = 0;
        long chunkSamples = 0;
        int index = 1;
        boolean startedOk = false;
        long began = System.currentTimeMillis();

        try {
            dir = SakhaStore.dir(this, sessionId);
            if (!dir.exists() && !dir.mkdirs()) throw new IllegalStateException("Could not create the recording folder");

            PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
            if (pm != null) {
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "pathshala:sakha-recorder");
                wakeLock.acquire(4 * 60 * 60 * 1000L);
            }

            int minBuf = AudioRecord.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
            if (minBuf <= 0) throw new IllegalStateException("This phone cannot record at 16 kHz");
            recorder = new AudioRecord(MediaRecorder.AudioSource.MIC, SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, Math.max(minBuf * 4, 32000));
            if (recorder.getState() != AudioRecord.STATE_INITIALIZED) throw new IllegalStateException("The microphone is not available");

            MediaFormat fmt = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, SAMPLE_RATE, 1);
            fmt.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC);
            fmt.setInteger(MediaFormat.KEY_BIT_RATE, BIT_RATE);
            fmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384);
            codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC);
            codec.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
            codec.start();

            recorder.startRecording();
            if (recorder.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
                throw new IllegalStateException("Another app is using the microphone");
            }
            watchForSilencing(recorder.getAudioSessionId());

            part = new File(dir, SakhaStore.chunkName(index) + ".part");
            out = new FileOutputStream(part);

            currentSession = sessionId;
            startedAt = began;
            chunksWritten = 0;
            lastError = null;
            running = true;
            startedOk = true;
            startedLatch.countDown();
            SakhaStore.writeMeta(this, sessionId, began, 0, snapshotGaps(), false);

            byte[] pcm = new byte[3200];   // 100 ms
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            byte[] adts = new byte[7];
            int readErrors = 0;

            while (!stopRequested) {
                int n = recorder.read(pcm, 0, pcm.length);
                if (n <= 0) {
                    readErrors += 1;
                    if (readErrors > 50) throw new IllegalStateException("The microphone stopped giving audio");
                    Thread.sleep(100);
                    continue;
                }
                readErrors = 0;
                feed(codec, pcm, n, totalSamples, false);
                totalSamples += n / 2;
                chunkSamples += n / 2;
                drain(codec, info, adts, out, false);

                if (chunkSamples >= CHUNK_SAMPLES) {
                    out.flush();
                    out.close();
                    finishPart(part);
                    chunksWritten = index;
                    index += 1;
                    chunkSamples = 0;
                    part = new File(dir, SakhaStore.chunkName(index) + ".part");
                    out = new FileOutputStream(part);
                    SakhaStore.writeMeta(this, sessionId, began, totalSamples / (double) SAMPLE_RATE, snapshotGaps(), false);
                }
            }

            feed(codec, pcm, 0, totalSamples, true);
            drain(codec, info, adts, out, true);
        } catch (Exception e) {
            Log.e(TAG, "recording failed", e);
            lastError = e.getMessage() == null ? "Recording failed" : e.getMessage();
        } finally {
            try { if (out != null) { out.flush(); out.close(); } } catch (Exception e) { Log.e(TAG, "close failed", e); }
            if (part != null && part.exists()) {
                if (part.length() > 0) { finishPart(part); chunksWritten = index; }
                else { //noinspection ResultOfMethodCallIgnored
                    part.delete(); }
            }
            try { if (recorder != null) { if (startedOk) recorder.stop(); recorder.release(); } } catch (Exception e) { Log.e(TAG, "recorder release failed", e); }
            try { if (codec != null) { codec.stop(); codec.release(); } } catch (Exception e) { Log.e(TAG, "codec release failed", e); }
            stopWatching();
            closeOpenGap();
            if (startedOk) {
                SakhaStore.writeMeta(this, sessionId, began, totalSamples / (double) SAMPLE_RATE, snapshotGaps(), true);
            }
            try { if (wakeLock != null && wakeLock.isHeld()) wakeLock.release(); } catch (Exception e) { Log.e(TAG, "wakelock release failed", e); }
            running = false;
            startedLatch.countDown();
            stoppedLatch.countDown();
            stopForeground(true);
            stopSelf();
        }
    }

    private static void finishPart(File part) {
        String p = part.getAbsolutePath();
        //noinspection ResultOfMethodCallIgnored
        part.renameTo(new File(p.substring(0, p.length() - ".part".length())));
    }

    private static void feed(MediaCodec codec, byte[] pcm, int len, long samplesSoFar, boolean end) {
        int tries = 0;
        while (tries < 200) {
            int i = codec.dequeueInputBuffer(10000);
            if (i >= 0) {
                ByteBuffer in = codec.getInputBuffer(i);
                if (in != null) {
                    in.clear();
                    if (len > 0) in.put(pcm, 0, len);
                }
                codec.queueInputBuffer(i, 0, Math.max(len, 0), samplesSoFar * 1000000L / SAMPLE_RATE,
                    end ? MediaCodec.BUFFER_FLAG_END_OF_STREAM : 0);
                return;
            }
            tries += 1;
        }
        throw new IllegalStateException("The audio encoder is not accepting data");
    }

    private static void drain(MediaCodec codec, MediaCodec.BufferInfo info, byte[] adts, FileOutputStream out, boolean toEnd)
        throws java.io.IOException {
        int idle = 0;
        while (true) {
            int o = codec.dequeueOutputBuffer(info, toEnd ? 10000 : 0);
            if (o == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!toEnd) return;
                idle += 1;
                if (idle > 200) return;
                continue;
            }
            if (o < 0) continue;   // format or buffers changed
            idle = 0;
            boolean config = (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0;
            if (!config && info.size > 0) {
                ByteBuffer buf = codec.getOutputBuffer(o);
                if (buf != null) {
                    byte[] frame = new byte[info.size];
                    buf.position(info.offset);
                    buf.limit(info.offset + info.size);
                    buf.get(frame);
                    writeAdtsHeader(adts, info.size + 7);
                    out.write(adts);
                    out.write(frame);
                }
            }
            boolean eos = (info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0;
            codec.releaseOutputBuffer(o, false);
            if (eos) return;
        }
    }

    /** 7-byte ADTS header: AAC-LC, 16 kHz (index 8), mono. */
    private static void writeAdtsHeader(byte[] h, int frameLength) {
        final int profile = 2, freqIdx = 8, chanCfg = 1;
        h[0] = (byte) 0xFF;
        h[1] = (byte) 0xF1;
        h[2] = (byte) (((profile - 1) << 6) + (freqIdx << 2) + (chanCfg >> 2));
        h[3] = (byte) (((chanCfg & 3) << 6) + (frameLength >> 11));
        h[4] = (byte) ((frameLength & 0x7FF) >> 3);
        h[5] = (byte) (((frameLength & 7) << 5) + 0x1F);
        h[6] = (byte) 0xFC;
    }

    // A phone call or another app can take the microphone; Android then feeds us silence.
    // We note when that starts and ends so the gap is visible on the recording.
    private void watchForSilencing(final int audioSessionId) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return;
        AudioManager am = (AudioManager) getSystemService(Context.AUDIO_SERVICE);
        if (am == null) return;
        recordingCallback = new AudioManager.AudioRecordingCallback() {
            @Override
            public void onRecordingConfigChanged(List<AudioRecordingConfiguration> configs) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return;
                boolean silenced = false;
                for (AudioRecordingConfiguration c : configs) {
                    if (c.getClientAudioSessionId() == audioSessionId && c.isClientSilenced()) silenced = true;
                }
                synchronized (gapLock) {
                    long now = System.currentTimeMillis();
                    if (silenced && silencedSince == 0) {
                        silencedSince = now;
                    } else if (!silenced && silencedSince != 0) {
                        addGap(silencedSince, now);
                        silencedSince = 0;
                    }
                }
            }
        };
        am.registerAudioRecordingCallback(recordingCallback, null);
    }

    private void stopWatching() {
        if (recordingCallback == null) return;
        AudioManager am = (AudioManager) getSystemService(Context.AUDIO_SERVICE);
        if (am != null) am.unregisterAudioRecordingCallback(recordingCallback);
        recordingCallback = null;
    }

    private void closeOpenGap() {
        synchronized (gapLock) {
            if (silencedSince != 0) {
                addGap(silencedSince, System.currentTimeMillis());
                silencedSince = 0;
            }
        }
    }

    private void addGap(long from, long to) {
        try {
            JSONObject g = new JSONObject();
            g.put("from", from);
            g.put("to", to);
            g.put("reason", "Microphone was taken by a call or another app");
            interruptions.put(g);
        } catch (Exception e) {
            Log.e(TAG, "addGap failed", e);
        }
    }

    private JSONArray snapshotGaps() {
        synchronized (gapLock) {
            try {
                return new JSONArray(interruptions.toString());
            } catch (Exception e) {
                return new JSONArray();
            }
        }
    }
}
