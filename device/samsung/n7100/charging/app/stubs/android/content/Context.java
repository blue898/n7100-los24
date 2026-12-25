package android.content;

public abstract class Context {
    public final String getString(int id) { throw new RuntimeException(); }
    public final <T> T getSystemService(Class<T> service) { throw new RuntimeException(); }
}
