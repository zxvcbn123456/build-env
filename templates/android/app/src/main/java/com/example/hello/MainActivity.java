package com.example.hello;

import android.app.Activity;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.LinearLayout;
import android.widget.TextView;

public class MainActivity extends Activity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER);

        TextView tv = new TextView(this);
        tv.setTextSize(20f);
        tv.setGravity(Gravity.CENTER);
        tv.setText("Hello from GitHub Actions\nSDK " + Build.VERSION.SDK_INT
                + "\n" + Build.MODEL);
        root.addView(tv);

        setContentView(root);
    }
}
