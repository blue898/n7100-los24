package android.view;

import com.android.internal.policy.IKeyguardDismissCallback;

public interface IWindowManager {
    void dismissKeyguard(IKeyguardDismissCallback callback, CharSequence message);
}
