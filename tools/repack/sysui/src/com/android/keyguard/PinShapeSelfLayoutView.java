package com.android.keyguard;

import android.content.Context;
import android.util.AttributeSet;
import android.view.ViewTreeObserver;

/**
 * The row of dots of a PIN that is being typed. It lays itself out.
 *
 * Every dot that is added or removed asks for a new layout. That request goes up to the window, so
 * each digit lays out the whole lock screen, which takes 130 ms and more on this phone. But the row
 * always fills its parent, and that has a fixed size: nothing else on the screen moves because of a
 * dot. So the request ends here, and only the row is laid out, before the next frame is drawn.
 */
public class PinShapeSelfLayoutView extends PinShapeNonHintingView
        implements ViewTreeObserver.OnPreDrawListener {
    /** A layout can ask for another one, when the dots stop fitting into the row. */
    private static final int MAX_LAYOUTS = 3;

    private boolean mLayoutWanted;

    public PinShapeSelfLayoutView(Context context, AttributeSet attrs) {
        super(context, attrs);
    }

    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        // Before the listeners of the transitions that move the dots: those have to find the dots
        // where the layout puts them, as they do after a layout of the window.
        getViewTreeObserver().addOnPreDrawListener(this);
    }

    @Override
    protected void onDetachedFromWindow() {
        getViewTreeObserver().removeOnPreDrawListener(this);
        mLayoutWanted = false;
        super.onDetachedFromWindow();
    }

    @Override
    public void requestLayout() {
        if (!isAttachedToWindow() || !isLaidOut()) {
            // without a place on the screen yet
            super.requestLayout();
            return;
        }
        mLayoutWanted = true;
        forceLayout();
        invalidate();
    }

    @Override
    public boolean onPreDraw() {
        for (int i = 0; mLayoutWanted && i < MAX_LAYOUTS; i++) {
            mLayoutWanted = false;
            forceLayout();
            measure(MeasureSpec.makeMeasureSpec(getWidth(), MeasureSpec.EXACTLY),
                    MeasureSpec.makeMeasureSpec(getHeight(), MeasureSpec.EXACTLY));
            layout(getLeft(), getTop(), getRight(), getBottom());
        }
        mLayoutWanted = false;
        return true;
    }
}
