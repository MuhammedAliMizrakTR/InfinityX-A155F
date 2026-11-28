/*
 * SPDX-License-Identifier: Apache-2.0
 */

package org.infinityx.simguard;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

public final class BootReceiver extends BroadcastReceiver {
    private static final String TAG = "SimGuard";

    @Override
    public void onReceive(Context context, Intent intent) {
        Log.i(TAG, "boot -> starting service (" + intent.getAction() + ")");
        try {
            context.startForegroundService(new Intent(context, SimGuardService.class));
        } catch (Throwable t) {
            Log.e(TAG, "could not start service", t);
        }
    }
}
