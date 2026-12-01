package com.agentedge.pathshala;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(SakhaRecorderPlugin.class);
        super.onCreate(savedInstanceState);
    }
}
