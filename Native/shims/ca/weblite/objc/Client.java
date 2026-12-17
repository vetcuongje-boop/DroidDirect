package ca.weblite.objc;

/**
 * No-op Objective-C bridge stub for iOS.
 * OpenJDK on iOS reports os.name = "Mac OS X", prompting Minecraft's signed
 * MacosUtil to call ca.weblite.objc (which relies on AppKit and desktop JNA).
 * Because java-objc-bridge is unsigned, replacing it avoids loading JNA while
 * leaving the signed Minecraft client JAR untouched.
 */
public class Client {
    private static final Client INSTANCE = new Client();

    public Client() {}

    public static Client getInstance() {
        return INSTANCE;
    }

    public Proxy sendProxy(String target, String selector, Object... args) {
        return new Proxy();
    }

    public Proxy sendProxy(Object target, String selector, Object... args) {
        return new Proxy();
    }

    public Proxy getProxy(long peer) {
        return new Proxy(peer);
    }

    public Object send(String target, String selector, Object... args) {
        return null;
    }

    public Object send(Object target, String selector, Object... args) {
        return null;
    }

    public Object send(long peer, String selector, Object... args) {
        return null;
    }

    public int sendInt(String target, String selector, Object... args) {
        return 0;
    }

    public boolean sendBoolean(String target, String selector, Object... args) {
        return false;
    }

    public String sendString(String target, String selector, Object... args) {
        return "";
    }
}
