package com.mojang.text2speech;

/** Silent {@link Narrator} implementation. */
public class NarratorDummy implements Narrator {
    public NarratorDummy() {}

    @Override
    public void say(String message, boolean interrupt) {}

    @Override
    public void say(String message, boolean interrupt, float volume) {}

    @Override
    public void clear() {}

    @Override
    public boolean active() {
        return false;
    }

    @Override
    public void destroy() {}
}
