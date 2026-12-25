package nu.lizzy.jellyxr.video;

import java.util.Arrays;

final class TextureTransform {
    private final float[] matrix = new float[16];
    private volatile int version;

    synchronized void update(float[] next) {
        if (version != 0 && Arrays.equals(matrix, next)) return;
        System.arraycopy(next, 0, matrix, 0, matrix.length);
        version = version == Integer.MAX_VALUE ? 1 : version + 1;
    }

    int version() { return version; }

    synchronized float[] snapshot() { return matrix.clone(); }
}
