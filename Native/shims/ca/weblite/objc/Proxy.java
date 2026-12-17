package ca.weblite.objc;

/** No-op Objective-C proxy stub paired with {@link Client}. */
public class Proxy {
    public Proxy() {}

    public Proxy(long peer) {}

    public long getPeer() {
        return 0L;
    }

    public Object send(String selector, Object... args) {
        return null;
    }

    public Object sendRaw(String selector, Object... args) {
        return null;
    }

    public int sendInt(String selector, Object... args) {
        return 0;
    }

    public boolean sendBoolean(String selector, Object... args) {
        return false;
    }

    public String sendString(String selector, Object... args) {
        return "";
    }

    public Proxy sendProxy(String selector, Object... args) {
        return this;
    }

    public Object get(String key) {
        return null;
    }

    public Proxy getProxy(String key) {
        return this;
    }

    public void set(String key, Object value) {}
}
