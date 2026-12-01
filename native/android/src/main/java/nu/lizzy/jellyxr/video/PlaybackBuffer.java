package nu.lizzy.jellyxr.video;

import android.app.ActivityManager;
import android.content.Context;
import android.util.Log;
import androidx.media3.exoplayer.DefaultLoadControl;

final class PlaybackBuffer {
    private static final int MIB = 1024 * 1024;
    private static final int STARTUP_MS = 6000;

    final int aheadMs;
    final int backMs;
    final int targetBytes;

    private PlaybackBuffer(int aheadMs, int backMs, int targetBytes) {
        this.aheadMs = aheadMs;
        this.backMs = backMs;
        this.targetBytes = targetBytes;
    }

    static DefaultLoadControl loadControl(Context context, long bitrate) {
        Runtime runtime = Runtime.getRuntime();
        long heapHeadroom = runtime.maxMemory() - (runtime.totalMemory() - runtime.freeMemory());
        long systemHeadroom = Long.MAX_VALUE;
        ActivityManager activity = context.getSystemService(ActivityManager.class);
        if (activity != null) {
            ActivityManager.MemoryInfo memory = new ActivityManager.MemoryInfo();
            activity.getMemoryInfo(memory);
            systemHeadroom = memory.lowMemory ? 0 : memory.availMem - memory.threshold;
        }
        PlaybackBuffer buffer = forMemory(heapHeadroom, systemHeadroom, bitrate);
        Log.i("JellyXRVideo", "Media3 buffer: ahead_ms=" + buffer.aheadMs + ", back_ms=" + buffer.backMs
            + ", target_bytes=" + buffer.targetBytes);
        return new DefaultLoadControl.Builder()
            .setBufferDurationsMs(STARTUP_MS, buffer.aheadMs, STARTUP_MS, STARTUP_MS)
            .setBackBuffer(buffer.backMs, buffer.backMs > 0)
            .setTargetBufferBytes(buffer.targetBytes)
            .setPrioritizeTimeOverSizeThresholds(true)
            .build();
    }

    static PlaybackBuffer forMemory(long heapHeadroom, long systemHeadroom, long bitrate) {
        int targetBytes = (int) Math.max(32 * MIB, Math.min(192 * MIB, Math.min(heapHeadroom / 2, systemHeadroom / 8)));
        boolean expanded = targetBytes >= 96 * MIB;
        int backMs = expanded ? 25000 : 15000;
        if (bitrate > 0) {
            long backBudget = targetBytes / 3;
            backMs = (int) Math.min(backMs, backBudget * 8000 / bitrate);
        }
        return new PlaybackBuffer(expanded ? 45000 : 30000, backMs, targetBytes);
    }
}
