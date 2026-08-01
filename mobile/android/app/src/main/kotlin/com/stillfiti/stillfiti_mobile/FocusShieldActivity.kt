package com.stillfiti.stillfiti_mobile

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/**
 * LAYER 1 — App Blocking
 *
 * FocusShieldActivity: Full-screen overlay launched by ShieldAccessibilityService
 * when the user opens a blocked app.
 *
 * Uses plain Activity (no AppCompat) — paired with StillFitiiShieldTheme in styles.xml.
 * Back-press always goes to Home, never back to the blocked app.
 */
class FocusShieldActivity : Activity() {

    companion object {
        private val MOTIVATIONAL_QUOTES = listOf(
            "Cravings are like waves — they rise, they fall.",
            "Every time you say no, your brain rewires a little.",
            "The discomfort you feel right now is recovery working.",
            "You blocked this app for a reason. That reason hasn't changed.",
            "Strength isn't the absence of temptation — it's not acting on it."
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Keep screen on and show over lock screen
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            @Suppress("DEPRECATION")
            setShowWhenLocked(true)
            @Suppress("DEPRECATION")
            setTurnScreenOn(true)
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }

        val blockedAppName = intent.getStringExtra("blockedAppName") ?: "This app"
        val daysClean = getDaysClean()
        val quoteIdx = (System.currentTimeMillis() / 60_000 % MOTIVATIONAL_QUOTES.size).toInt()
        val quote = MOTIVATIONAL_QUOTES[quoteIdx]

        buildUI(blockedAppName, daysClean, quote)
    }

    private fun getDaysClean(): Int {
        val prefs: SharedPreferences =
            getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val cleanDateStr = prefs.getString("flutter.cleanDate", null) ?: return 0
        return try {
            val cleanDate = java.time.Instant.parse(cleanDateStr)
            val now = java.time.Instant.now()
            java.time.temporal.ChronoUnit.DAYS.between(cleanDate, now).toInt().coerceAtLeast(0)
        } catch (e: Exception) {
            0
        }
    }

    private fun goToHome() {
        val homeIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_HOME)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
        }
        startActivity(homeIntent)
        finish()
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        // Never go back to the blocked app — always go to the home screen
        goToHome()
    }

    private fun buildUI(blockedAppName: String, daysClean: Int, quote: String) {
        val density = resources.displayMetrics.density
        fun px(dp: Int) = (dp * density).toInt()

        // Root layout
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xFF0F1A12.toInt())
            gravity = android.view.Gravity.CENTER
            setPadding(px(28), px(48), px(28), px(48))
        }

        // Shield icon
        val iconText = TextView(this).apply {
            text = "🛡️"
            textSize = 56f
            gravity = android.view.Gravity.CENTER
        }
        root.addView(iconText)
        root.addView(spacer(dp, 24))

        // App name label (uppercase small text)
        val appLabel = TextView(this).apply {
            text = blockedAppName.uppercase()
            textSize = 11f
            setTextColor(0xFF5E7A67.toInt())
            gravity = android.view.Gravity.CENTER
            letterSpacing = 0.20f
        }
        root.addView(appLabel)
        root.addView(spacer(dp, 10))

        // Main message
        val mainMessage = TextView(this).apply {
            text = "This app is blocked."
            textSize = 24f
            setTextColor(0xFFF9F7F2.toInt())
            gravity = android.view.Gravity.CENTER
            setTypeface(typeface, android.graphics.Typeface.BOLD)
        }
        root.addView(mainMessage)
        root.addView(spacer(dp, 10))

        // Sub message
        val subMessage = TextView(this).apply {
            text = "You added this block to protect your recovery.\nThat took courage."
            textSize = 13f
            setTextColor(0xFF8FA896.toInt())
            gravity = android.view.Gravity.CENTER
            setLineSpacing(0f, 1.5f)
        }
        root.addView(subMessage)
        root.addView(spacer(dp, 36))

        // Streak card
        val streakCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = android.view.Gravity.CENTER
            background = android.graphics.drawable.GradientDrawable().apply {
                setColor(0xFF1A2B1E.toInt())
                cornerRadius = 48f
            }
            setPadding(px(24), px(20), px(24), px(20))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        val streakNumber = TextView(this).apply {
            text = "$daysClean"
            textSize = 48f
            setTextColor(0xFF6B9975.toInt())
            gravity = android.view.Gravity.CENTER
            setTypeface(typeface, android.graphics.Typeface.BOLD)
        }
        val streakLabel = TextView(this).apply {
            text = if (daysClean == 1) "day clean" else "days clean"
            textSize = 13f
            setTextColor(0xFF5E7A67.toInt())
            gravity = android.view.Gravity.CENTER
        }
        streakCard.addView(streakNumber)
        streakCard.addView(streakLabel)
        root.addView(streakCard)
        root.addView(spacer(dp, 24))

        // Quote card
        val quoteCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = android.view.Gravity.CENTER
            background = android.graphics.drawable.GradientDrawable().apply {
                setColor(0xFF161F18.toInt())
                cornerRadius = 28f
            }
            setPadding(px(20), px(16), px(20), px(16))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        val quoteText = TextView(this).apply {
            text = "\"$quote\""
            textSize = 12f
            setTextColor(0xFF6B8070.toInt())
            gravity = android.view.Gravity.CENTER
            setLineSpacing(0f, 1.5f)
            setTypeface(typeface, android.graphics.Typeface.ITALIC)
        }
        quoteCard.addView(quoteText)
        root.addView(quoteCard)
        root.addView(spacer(dp, 36))

        // Go Back button
        val backButton = Button(this).apply {
            text = "← Go Back to Safety"
            textSize = 14f
            setTextColor(0xFFF9F7F2.toInt())
            background = android.graphics.drawable.GradientDrawable().apply {
                setColor(0xFF2E4D35.toInt())
                cornerRadius = 50f
            }
            setPadding(0, px(16), 0, px(16))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
            setOnClickListener { goToHome() }
        }
        root.addView(backButton)

        setContentView(root)
    }

    private fun spacer(density: Float, dpHeight: Int): android.view.View {
        return android.view.View(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                (dpHeight * density).toInt()
            )
        }
    }
}

// Extension to avoid confusion between Int dp and the function px()
private val Activity.dp get() = resources.displayMetrics.density
