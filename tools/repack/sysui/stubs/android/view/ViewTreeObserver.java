package android.view;

public final class ViewTreeObserver {
    public interface OnPreDrawListener {
        boolean onPreDraw();
    }

    public native void addOnPreDrawListener(OnPreDrawListener listener);
    public native void removeOnPreDrawListener(OnPreDrawListener victim);
}
