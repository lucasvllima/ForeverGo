package com.winlator.widget;

import android.annotation.SuppressLint;
import android.content.Context;
import android.os.Build;
import android.view.Surface;
import android.view.SurfaceControl;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import androidx.annotation.NonNull;

import com.winlator.renderer.ASurfaceRenderer;
import com.winlator.renderer.VulkanRenderer;
import com.winlator.renderer.XServerRenderer;
import com.winlator.xserver.Drawable;
import com.winlator.xserver.XServer;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

@SuppressLint("ViewConstructor")
public class XServerView extends SurfaceView implements SurfaceHolder.Callback, XServerRendererView {
    private XServerRenderer renderer;
    private final XServer xServer;
    private final ExecutorService eventExecutor = Executors.newSingleThreadExecutor();
    private int frameRateLimit = 0;
    private int appliedSurfaceRate = -1;

    public XServerView(Context context, XServer xServer, String selectedRenderer) {
        super(context);
        setLayoutParams(new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        getHolder().addCallback(this);
        this.xServer = xServer;
        if (selectedRenderer.equalsIgnoreCase("vulkan")) {
            Drawable.DRAWABLE_ASR_MODE(false);
            renderer = new VulkanRenderer(this, xServer);
        } else if (selectedRenderer.equalsIgnoreCase("surfaceflinger")) {
            Drawable.DRAWABLE_ASR_MODE(true);
            renderer = new ASurfaceRenderer(this, xServer);
        }
    }

    public XServer getxServer() {
        return xServer;
    }

    public XServerRenderer getRenderer() {
        return renderer;
    }

    @Override
    public void surfaceCreated(@NonNull SurfaceHolder holder) {
        appliedSurfaceRate = -1;
        applySurfaceFrameRate(holder.getSurface(), frameRateLimit);
        if (renderer instanceof VulkanRenderer vkRenderer) {
            vkRenderer.onSurfaceCreated(holder.getSurface());
        }
        if (renderer instanceof ASurfaceRenderer scRenderer) {
            scRenderer.onSurfaceCreated(holder.getSurface());
        }
    }

    @Override
    public void surfaceChanged(@NonNull SurfaceHolder holder, int format, int width, int height) {
        appliedSurfaceRate = -1;
        applySurfaceFrameRate(holder.getSurface(), frameRateLimit);
        if (renderer instanceof VulkanRenderer vkRenderer) {
            vkRenderer.onSurfaceChanged(width, height);
        }
        if (renderer instanceof ASurfaceRenderer aRenderer) {
            aRenderer.onSurfaceChanged(width, height);
        }
    }

    @Override
    public void surfaceDestroyed(@NonNull SurfaceHolder holder) {
        appliedSurfaceRate = -1;
        if (renderer instanceof VulkanRenderer vkRenderer) {
            vkRenderer.onSurfaceDestroyed();
        }
        if (renderer instanceof ASurfaceRenderer aRenderer) {
            aRenderer.onSurfaceDestroyed();
        }
    }

    public void queueEvent(Runnable r) {
        eventExecutor.execute(r);
    }

    public void onPause() {}
    public void onResume() {}

    public int getFrameRateLimit() {
        return frameRateLimit;
    }

    public void setFrameRateLimit(int frameRateLimit) {
        int next = Math.max(0, frameRateLimit);
        this.frameRateLimit = next;
        SurfaceHolder holder = getHolder();
        if (holder != null) {
            applySurfaceFrameRate(holder.getSurface(), next);
        }
        if (renderer instanceof VulkanRenderer vkRenderer) {
            vkRenderer.setFpsLimit(next);
        }
    }

    /**
     * Votes the player's chosen FPS limit on the SurfaceView's SurfaceControl so LTPO/variable-refresh
     * panels (e.g. 120 Hz -> 60/30 Hz) can step down seamlessly both at launch and mid-session while
     * Vulkan owns the Surface producer. Clears the vote with 0f when uncapped or with FrameGen 2x+.
     */
    private void applySurfaceFrameRate(Surface surface, int limit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return;
        if (appliedSurfaceRate == limit) return;
        float rate = limit > 0 ? (float) limit : 0f;
        try {
            SurfaceControl sc = getSurfaceControl();
            if (sc != null && sc.isValid()) {
                try (SurfaceControl.Transaction tx = new SurfaceControl.Transaction()) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        tx.setFrameRate(
                            sc,
                            rate,
                            Surface.FRAME_RATE_COMPATIBILITY_DEFAULT,
                            Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS
                        );
                    } else {
                        tx.setFrameRate(sc, rate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT);
                    }
                    tx.apply();
                }
                appliedSurfaceRate = limit;
                return;
            }
            if (surface == null || !surface.isValid()) return;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                surface.setFrameRate(
                    rate,
                    Surface.FRAME_RATE_COMPATIBILITY_DEFAULT,
                    Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS
                );
            } else {
                surface.setFrameRate(rate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT);
            }
            appliedSurfaceRate = limit;
        } catch (Throwable ignored) {
            // Device or surface refused the vote; keep running without affecting rendering.
        }
    }

    public void requestRender() {
        if (renderer instanceof VulkanRenderer vkRenderer) {
            vkRenderer.queueSceneUpdate();
        }
        if (renderer instanceof ASurfaceRenderer aRenderer) {
            aRenderer.updateScene();
        }
    }
}
