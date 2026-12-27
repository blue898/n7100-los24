package android.view;

public class View {
    public static class MeasureSpec {
        public static final int EXACTLY = 1 << 30;

        public static native int makeMeasureSpec(int size, int mode);
    }

    protected native void onAttachedToWindow();
    protected native void onDetachedFromWindow();
    public native ViewTreeObserver getViewTreeObserver();
    public native boolean isAttachedToWindow();
    public native boolean isLaidOut();
    public native void requestLayout();
    public native void forceLayout();
    public native void invalidate();
    public final native void measure(int widthMeasureSpec, int heightMeasureSpec);
    public native void layout(int l, int t, int r, int b);
    public final native int getLeft();
    public final native int getTop();
    public final native int getRight();
    public final native int getBottom();
    public final native int getWidth();
    public final native int getHeight();
}
