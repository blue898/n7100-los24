package android.icu.text;

public class MeasureFormat extends UFormat {
    public enum FormatWidth { WIDE, SHORT, NARROW, NUMERIC }
    public static MeasureFormat getInstance(java.util.Locale locale, FormatWidth width) {
        throw new RuntimeException();
    }
    @Override
    public StringBuffer format(Object o, StringBuffer to, java.text.FieldPosition position) {
        throw new RuntimeException();
    }
    @Override
    public Object parseObject(String source, java.text.ParsePosition position) {
        throw new RuntimeException();
    }
}
