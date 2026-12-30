package com.android.internal.os;

import android.view.KeyEvent;

public interface DeviceKeyHandler {
    KeyEvent handleKeyEvent(KeyEvent event);
}
