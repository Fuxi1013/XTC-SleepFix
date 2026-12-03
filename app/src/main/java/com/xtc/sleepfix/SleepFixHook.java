package com.xtc.sleepfix;

import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XC_MethodReplacement;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.XposedHelpers;
import de.robv.android.xposed.callbacks.XC_LoadPackage;

/**
 * Removes the XTC/BBK "long sleep kill third party app" restriction in system_server.
 *
 * Primary hook: ActivityManagerService.isLongSleep() -> false
 *   disables the whole 3-minute screen-off sweep (kill, broadcast gating,
 *   third-party service restart refusal).
 *
 * Fallback hooks: kill entry points filtered by the vendor reason string,
 *   so the sweep is still blocked even if isLongSleep() is renamed/removed.
 */
public class SleepFixHook implements IXposedHookLoadPackage {

    private static final String TAG = "[XTC-SleepFix] ";
    private static final String KILL_REASON = "long sleep kill third party app";

    private static final String AMS = "com.android.server.am.ActivityManagerService";
    private static final String PR  = "com.android.server.am.ProcessRecord";
    private static final String PL  = "com.android.server.am.ProcessList";

    @Override
    public void handleLoadPackage(XC_LoadPackage.LoadPackageParam lpparam) {
        // system_server runs in package "android"
        if (!"android".equals(lpparam.packageName)) {
            return;
        }

        // 1) primary switch: no long-sleep state at all
        try {
            XposedHelpers.findAndHookMethod(AMS, lpparam.classLoader, "isLongSleep",
                    XC_MethodReplacement.returnConstant(Boolean.FALSE));
            XposedBridge.log(TAG + "isLongSleep() hooked -> false");
        } catch (Throwable t) {
            XposedBridge.log(TAG + "hook isLongSleep failed: " + t);
        }

        // 2) fallback: block kills whose reason is the sleep sweep
        Class<?> processRecord;
        try {
            processRecord = XposedHelpers.findClass(PR, lpparam.classLoader);
        } catch (Throwable t) {
            XposedBridge.log(TAG + "find ProcessRecord failed: " + t);
            return;
        }

        int hooked = 0;
        int total = 0;

        // ProcessRecord.kill(String reason, int reasonUid, boolean killGroup)
        total++;
        hooked += hookKill(lpparam.classLoader, PR, "kill",
                new Class<?>[]{String.class, int.class, boolean.class}, false);

        // ProcessRecord.kill(String reason, int reasonUid, int reasonPid, boolean killGroup)
        total++;
        hooked += hookKill(lpparam.classLoader, PR, "kill",
                new Class<?>[]{String.class, int.class, int.class, boolean.class}, false);

        // ProcessList.removeProcessLocked(ProcessRecord, boolean, boolean, int, String)
        total++;
        hooked += hookKill(lpparam.classLoader, PL, "removeProcessLocked",
                new Class<?>[]{processRecord, boolean.class, boolean.class, int.class, String.class}, true);

        // ProcessList.removeProcessLocked(ProcessRecord, boolean, boolean, int, int, String)
        total++;
        hooked += hookKill(lpparam.classLoader, PL, "removeProcessLocked",
                new Class<?>[]{processRecord, boolean.class, boolean.class, int.class, int.class,
                        String.class}, true);

        XposedBridge.log(TAG + "kill-by-reason hooks installed: " + hooked + "/" + total);
    }

    private int hookKill(ClassLoader cl, String className, String methodName,
                         Class<?>[] paramTypes, final boolean booleanReturn) {
        try {
            Object[] callArgs = new Object[paramTypes.length + 1];
            System.arraycopy(paramTypes, 0, callArgs, 0, paramTypes.length);
            callArgs[paramTypes.length] = new XC_MethodHook() {
                @Override
                protected void beforeHookedMethod(MethodHookParam param) {
                    String reason = findSleepReason(param.args);
                    if (reason != null) {
                        XposedBridge.log(TAG + "blocked kill: " + reason);
                        param.setResult(booleanReturn ? Boolean.FALSE : null);
                    }
                }
            };
            XposedHelpers.findAndHookMethod(className, cl, methodName, callArgs);
            return 1;
        } catch (Throwable t) {
            XposedBridge.log(TAG + "hook " + className + "." + methodName + " failed: " + t);
            return 0;
        }
    }

    private static String findSleepReason(Object[] args) {
        if (args == null) {
            return null;
        }
        for (Object arg : args) {
            if (arg instanceof String && ((String) arg).startsWith(KILL_REASON)) {
                return (String) arg;
            }
        }
        return null;
    }
}
