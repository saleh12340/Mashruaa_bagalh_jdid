/*
 * Android compatibility implementation based on the OpenJDK SwitchPoint API.
 * Copyright (c) 2010, 2013, Oracle and/or its affiliates.
 * Licensed under GPLv2 with the Classpath Exception; see the OpenJDK license.
 */
package java.lang.invoke;

/**
 * Compatibility implementation for Android releases where SwitchPoint is absent.
 * JRuby uses this JDK type during startup. This implementation uses Android's
 * MethodHandle and MutableCallSite support and preserves SwitchPoint semantics.
 */
public class SwitchPoint {
    private static final MethodHandle K_TRUE =
            MethodHandles.constant(boolean.class, true);
    private static final MethodHandle K_FALSE =
            MethodHandles.constant(boolean.class, false);

    private final MutableCallSite callSite;
    private final MethodHandle invoker;

    public SwitchPoint() {
        callSite = new MutableCallSite(K_TRUE);
        invoker = callSite.dynamicInvoker();
    }

    public boolean hasBeenInvalidated() {
        return callSite.getTarget() != K_TRUE;
    }

    public MethodHandle guardWithTest(MethodHandle target, MethodHandle fallback) {
        if (callSite.getTarget() == K_FALSE) {
            return fallback;
        }
        return MethodHandles.guardWithTest(invoker, target, fallback);
    }

    public static void invalidateAll(SwitchPoint[] switchPoints) {
        if (switchPoints == null) {
            throw new NullPointerException("switchPoints");
        }
        for (int i = 0; i < switchPoints.length; i++) {
            SwitchPoint point = switchPoints[i];
            if (point == null) {
                throw new NullPointerException("switchPoints[" + i + "]");
            }
            point.callSite.setTarget(K_FALSE);
        }
    }
}
