package com.mojang.text2speech;

/**
 * Silent iOS replacement for com.mojang:text2speech.
 * Excludes desktop native speech synthesis (AppKit NSSpeechSynthesizer / JNA).
 */
public interface Narrator {
    Narrator EMPTY = new NarratorDummy();

    void say(String message, boolean interrupt);

    default void say(String message, boolean interrupt, float volume) {}

    void clear();

    boolean active();

    void destroy();

    static Narrator getNarrator() {
        return EMPTY;
    }

    static void setJNAPath(String sep) {}

    class InitializeException extends Exception {
        private static final long serialVersionUID = 1L;

        public InitializeException(String message) {
            super(message);
        }

        public InitializeException(String message, Throwable cause) {
            super(message, cause);
        }

        public InitializeException(Throwable cause) {
            super(cause);
        }
    }
}
