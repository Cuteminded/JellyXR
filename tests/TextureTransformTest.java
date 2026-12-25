package nu.lizzy.jellyxr.video;

public final class TextureTransformTest {
    public static void main(String[] args) {
        TextureTransform transform = new TextureTransform();
        float[] frame = new float[16];
        if (transform.version() != 0) throw new AssertionError("No frame before the first update");
        transform.update(frame);
        int first = transform.version();
        if (first == 0) throw new AssertionError("The first matrix must be published");
        transform.update(frame.clone());
        if (transform.version() != first) throw new AssertionError("Identical matrices must reuse the version");
        frame[12] = 0.25f;
        transform.update(frame);
        if (transform.version() == first) throw new AssertionError("A changed matrix must be published");
        frame[12] = 0;
        transform.snapshot()[12] = 1;
        if (transform.snapshot()[12] != 0.25f) throw new AssertionError("The published matrix must be independent of both buffers");
        System.out.println("Texture transform checks: PASS");
    }
}
