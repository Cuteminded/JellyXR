package nu.lizzy.jellyxr.video;

import android.media.MediaCodecInfo;
import android.media.MediaCodecInfo.CodecCapabilities;
import android.media.MediaCodecInfo.CodecProfileLevel;
import android.media.MediaCodecList;
import android.media.MediaFormat;
import android.util.Log;
import java.util.Locale;
import java.util.TreeSet;

final class HardwareDecoders {
    static final int UNKNOWN = 0;
    static final int HARDWARE = 1;
    static final int UNSUPPORTED = 2;

    private volatile MediaCodecInfo[] codecs;
    private volatile String summary = "Checking Android hardware decoders...";

    void scan() {
        try {
            MediaCodecInfo[] devices = new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos();
            TreeSet<String> types = new TreeSet<>();
            for (MediaCodecInfo device : devices) {
                if (!isHardwareDecoder(device)) continue;
                for (String type : device.getSupportedTypes()) {
                    if (type.startsWith("video/")) types.add(type.substring("video/".length()));
                }
            }

            codecs = devices;
            summary = types.isEmpty() ? "Android reported no hardware video decoders."
                : "Android reported hardware decoders for " + String.join(", ", types) + ".";
        } catch (RuntimeException error) {
            summary = "Android hardware decoder information is unavailable.";
            Log.w("JellyXRVideo", "Cannot query Android video decoders", error);
        }
    }

    String summary() { return summary; }

    int active(String name) {
        MediaCodecInfo[] devices = codecs;
        if (devices == null) return UNKNOWN;

        for (MediaCodecInfo device : devices) {
            if (!name.equals(device.getName()) && !name.equals(device.getCanonicalName())) continue;
            if (device.isHardwareAccelerated()) return HARDWARE;
            return device.isSoftwareOnly() ? UNSUPPORTED : UNKNOWN;
        }
        return UNKNOWN;
    }

    int supports(String codec, String profile, int depth, int width, int height, double fps) {
        MediaCodecInfo[] devices = codecs;
        String mime = mimeType(codec);
        if (devices == null || mime == null) return UNKNOWN;

        int requestedProfile = profileId(codec, profile, depth);
        int result = UNSUPPORTED;
        for (MediaCodecInfo device : devices) {
            if (!isHardwareDecoder(device)) continue;
            for (String type : device.getSupportedTypes()) {
                if (!type.equalsIgnoreCase(mime)) continue;
                int support = checkFormat(device, type, requestedProfile, width, height, fps);
                if (support == HARDWARE) return HARDWARE;
                if (support == UNKNOWN) result = UNKNOWN;
            }
        }
        return result;
    }

    private static boolean isHardwareDecoder(MediaCodecInfo device) {
        return !device.isEncoder() && device.isHardwareAccelerated();
    }

    private static int checkFormat(MediaCodecInfo device, String type, int profile, int width, int height, double fps) {
        try {
            CodecCapabilities caps = device.getCapabilitiesForType(type);
            if (profile == 0 || width <= 0 || height <= 0 || fps <= 0) return UNKNOWN;

            MediaFormat format = MediaFormat.createVideoFormat(type, width, height);
            format.setInteger(MediaFormat.KEY_PROFILE, profile);
            format.setFloat(MediaFormat.KEY_FRAME_RATE, (float) fps);
            if (!caps.isFormatSupported(format)) return UNSUPPORTED;
            return caps.getVideoCapabilities().areSizeAndRateSupported(width, height, fps) ? HARDWARE : UNSUPPORTED;
        } catch (RuntimeException error) {
            return UNKNOWN;
        }
    }

    private static String mimeType(String codec) {
        return switch (codec) {
            case "h264" -> MediaFormat.MIMETYPE_VIDEO_AVC;
            case "hevc" -> MediaFormat.MIMETYPE_VIDEO_HEVC;
            case "av1" -> MediaFormat.MIMETYPE_VIDEO_AV1;
            case "vp8" -> MediaFormat.MIMETYPE_VIDEO_VP8;
            case "vp9" -> MediaFormat.MIMETYPE_VIDEO_VP9;
            case "mpeg2video" -> MediaFormat.MIMETYPE_VIDEO_MPEG2;
            case "mpeg4" -> MediaFormat.MIMETYPE_VIDEO_MPEG4;
            default -> null;
        };
    }

    private static int profileId(String codec, String profile, int depth) {
        String name = profile.toLowerCase(Locale.ROOT);
        if (codec.equals("h264") && depth == 8) {
            return switch (name) {
                case "constrained baseline" -> CodecProfileLevel.AVCProfileConstrainedBaseline;
                case "baseline" -> CodecProfileLevel.AVCProfileBaseline;
                case "main" -> CodecProfileLevel.AVCProfileMain;
                case "high" -> CodecProfileLevel.AVCProfileHigh;
                default -> 0;
            };
        }
        if (codec.equals("hevc")) {
            if (name.equals("main") && depth == 8) return CodecProfileLevel.HEVCProfileMain;
            if (name.equals("main 10") && depth == 10) return CodecProfileLevel.HEVCProfileMain10;
        }
        if (codec.equals("vp9")) {
            if (name.equals("profile 0") && depth == 8) return CodecProfileLevel.VP9Profile0;
            if (name.equals("profile 2") && depth == 10) return CodecProfileLevel.VP9Profile2;
        }
        if (codec.equals("av1") && name.equals("main")) {
            if (depth == 8) return CodecProfileLevel.AV1ProfileMain8;
            if (depth == 10) return CodecProfileLevel.AV1ProfileMain10;
        }
        return 0;
    }
}
