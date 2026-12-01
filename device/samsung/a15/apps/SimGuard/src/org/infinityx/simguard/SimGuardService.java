/*
 * SPDX-License-Identifier: Apache-2.0
 *
 * SimGuard — A155F "6 saat sonra SIM düşüyor" regülasyonu.
 *
 * Neden var: A155F (MT6789 + One UI 15 vendor) cihazlarda modem bazen
 * SERVICE_STATE_OUT_OF_SERVICE'ta kilitli kalıyor; kullanıcı uçak modunu
 * açıp kapatınca düzeliyor. Uçak modu = radyo kapat + aç. Bu servis aynı
 * işi otomatik ve kullanıcıya görünmeden yapar.
 *
 * Yetki: MODIFY_PHONE_STATE (priv-app + privapp-permissions allowlist).
 */

package org.infinityx.simguard;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.SystemClock;
import android.telephony.ServiceState;
import android.telephony.TelephonyManager;
import android.util.Log;

public final class SimGuardService extends Service {
    private static final String TAG = "SimGuard";

    /** Ağ yoksa bu kadar bekledikten sonra radyoyu döngüye sok. */
    private static final long OUT_OF_SERVICE_GRACE_MS = 90_000L;
    /** İki radyo döngüsü arasındaki en kısa süre (spam koruması). */
    private static final long MIN_CYCLE_INTERVAL_MS = 10 * 60_000L;
    /** Aynı anda en fazla kaç döngü denenecek. */
    private static final int MAX_CYCLES_PER_HOUR = 3;

    private TelephonyManager mTelephony;
    private Handler mHandler;
    private BroadcastReceiver mStateReceiver;

    private long mOutOfServiceSince = 0L;
    private long mLastCycleAt = 0L;
    private int mCyclesThisHour = 0;
    private long mHourStartedAt = 0L;

    @Override
    public void onCreate() {
        super.onCreate();
        mHandler = new Handler(Looper.getMainLooper());
        mTelephony = getSystemService(TelephonyManager.class);
        startForegroundNotification();
        registerListener();
        Log.i(TAG, "started (sim state=" + simStateName() + ")");
    }

    private void startForegroundNotification() {
        NotificationManager nm = getSystemService(NotificationManager.class);
        NotificationChannel ch = new NotificationChannel(
                "simguard", "SimGuard",
                NotificationManager.IMPORTANCE_MIN);
        ch.setDescription("Cellular modem watchdog");
        nm.createNotificationChannel(ch);

        Notification n = new Notification.Builder(this, "simguard")
                .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
                .setContentTitle("SimGuard")
                .setContentText("Cellular watchdog active")
                .setOngoing(true)
                .build();
        startForeground(1, n, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
    }

    private void registerListener() {
        if (mTelephony == null) {
            Log.w(TAG, "no TelephonyManager");
            return;
        }
        // PhoneStateListener API 31'de deprecated; Android 17'de kaldırılma riski
        // var. ACTION_SERVICE_STATE_CHANGED her sürümde public ve sabit.
        mStateReceiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context ctx, Intent intent) {
                try {
                    onServiceState(mTelephony.getServiceState());
                } catch (Throwable t) {
                    Log.w(TAG, "service state read failed", t);
                }
            }
        };
        registerReceiver(mStateReceiver,
                new IntentFilter(TelephonyManager.ACTION_SERVICE_STATE_CHANGED),
                Context.RECEIVER_NOT_EXPORTED);
        try {
            onServiceState(mTelephony.getServiceState());
        } catch (Throwable t) {
            Log.w(TAG, "initial service state read failed", t);
        }
    }

    private void onServiceState(ServiceState ss) {
        boolean oos = ss != null && ss.getState() == ServiceState.STATE_OUT_OF_SERVICE;
        if (oos && mOutOfServiceSince == 0L) {
            mOutOfServiceSince = SystemClock.elapsedRealtime();
            Log.w(TAG, "out of service — grace timer started");
        } else if (!oos) {
            if (mOutOfServiceSince != 0L) {
                Log.i(TAG, "service restored");
            }
            mOutOfServiceSince = 0L;
        }
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        mHandler.removeCallbacks(mTick);
        mHandler.postDelayed(mTick, 30_000L);
        return START_STICKY;
    }

    private final Runnable mTick = new Runnable() {
        @Override
        public void run() {
            try {
                evaluate();
            } catch (Throwable t) {
                Log.e(TAG, "tick failed", t);
            }
            mHandler.postDelayed(this, 30_000L);
        }
    };

    private void evaluate() {
        if (mTelephony == null || mOutOfServiceSince == 0L) {
            return;
        }
        long now = SystemClock.elapsedRealtime();
        if (now - mOutOfServiceSince < OUT_OF_SERVICE_GRACE_MS) {
            return;
        }
        if (mTelephony.getSimState() != TelephonyManager.SIM_STATE_READY) {
            Log.w(TAG, "SIM not ready — not touching radio");
            return;
        }
        if (now - mLastCycleAt < MIN_CYCLE_INTERVAL_MS) {
            return;
        }
        if (now - mHourStartedAt > 3_600_000L) {
            mHourStartedAt = now;
            mCyclesThisHour = 0;
        }
        if (mCyclesThisHour >= MAX_CYCLES_PER_HOUR) {
            Log.w(TAG, "cycle limit reached this hour");
            return;
        }
        cycleRadio(now);
    }

    private void cycleRadio(long now) {
        mLastCycleAt = now;
        mCyclesThisHour++;
        Log.w(TAG, "cycling radio (attempt " + mCyclesThisHour + ")");
        try {
            mTelephony.setRadioEnabled(false);
        } catch (Throwable t) {
            Log.e(TAG, "setRadioEnabled(false) denied", t);
            return;
        }
        mHandler.postDelayed(() -> {
            try {
                mTelephony.setRadioEnabled(true);
                Log.i(TAG, "radio re-enabled");
            } catch (Throwable t) {
                Log.e(TAG, "setRadioEnabled(true) denied", t);
            }
            mOutOfServiceSince = 0L;
        }, 4_000L);
    }

    private String simStateName() {
        if (mTelephony == null) {
            return "n/a";
        }
        switch (mTelephony.getSimState()) {
            case TelephonyManager.SIM_STATE_READY:
                return "READY";
            case TelephonyManager.SIM_STATE_ABSENT:
                return "ABSENT";
            case TelephonyManager.SIM_STATE_PIN_REQUIRED:
                return "PIN_REQUIRED";
            case TelephonyManager.SIM_STATE_PUK_REQUIRED:
                return "PUK_REQUIRED";
            case TelephonyManager.SIM_STATE_NETWORK_LOCKED:
                return "NETWORK_LOCKED";
            default:
                return "OTHER";
        }
    }

    @Override
    public void onDestroy() {
        mHandler.removeCallbacksAndMessages(null);
        if (mStateReceiver != null) {
            try {
                unregisterReceiver(mStateReceiver);
            } catch (Throwable t) {
                Log.w(TAG, "unregister failed", t);
            }
            mStateReceiver = null;
        }
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
