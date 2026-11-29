/**
 * StillFiti — Legal & Compliance Routes
 * Serves responsive, public HTML pages for Privacy Policy, Terms of Service, and Account Deletion.
 * Required for Google Play Store compliance.
 */

const express = require('express');
const router = express.Router();

function renderPage(title, contentHtml) {
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${title} — StillFiti</title>
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
  <link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700&display=swap" rel="stylesheet">
  <style>
    :root {
      --primary: #3A6D47;
      --primary-light: #5A8F67;
      --bg: #F8FAF8;
      --card-bg: #FFFFFF;
      --text-main: #1D2B20;
      --text-muted: #5C6E60;
      --border: #E2EAE3;
      --accent: #D7E7D9;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      font-family: 'Plus Jakarta Sans', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
      background-color: var(--bg);
      color: var(--text-main);
      line-height: 1.65;
      padding: 32px 16px 80px;
    }
    .container {
      max-width: 780px;
      margin: 0 auto;
      background: var(--card-bg);
      border: 1px solid var(--border);
      border-radius: 16px;
      padding: 40px;
      box-shadow: 0 4px 20px rgba(58, 109, 71, 0.05);
    }
    .header {
      border-bottom: 2px solid var(--border);
      padding-bottom: 24px;
      margin-bottom: 32px;
    }
    .brand {
      display: inline-flex;
      align-items: center;
      gap: 10px;
      font-weight: 700;
      font-size: 1.25rem;
      color: var(--primary);
      text-decoration: none;
      margin-bottom: 16px;
    }
    .brand-icon {
      width: 32px;
      height: 32px;
      background: var(--primary);
      color: white;
      border-radius: 8px;
      display: flex;
      align-items: center;
      justify-content: center;
      font-weight: 800;
      font-size: 1.1rem;
    }
    h1 {
      font-size: 1.85rem;
      color: var(--text-main);
      font-weight: 700;
      letter-spacing: -0.02em;
      margin-bottom: 8px;
    }
    .meta {
      font-size: 0.9rem;
      color: var(--text-muted);
    }
    h2 {
      font-size: 1.25rem;
      color: var(--primary);
      margin: 32px 0 12px;
      font-weight: 600;
    }
    p, ul, ol {
      margin-bottom: 16px;
      color: var(--text-main);
      font-size: 1rem;
    }
    ul, ol {
      padding-left: 24px;
    }
    li { margin-bottom: 8px; }
    .highlight-box {
      background: var(--accent);
      border-left: 4px solid var(--primary);
      padding: 16px 20px;
      border-radius: 8px;
      margin: 24px 0;
      font-size: 0.95rem;
      color: #1A3A22;
    }
    .highlight-box strong { color: var(--primary); }
    footer {
      text-align: center;
      margin-top: 40px;
      font-size: 0.85rem;
      color: var(--text-muted);
    }
    footer a {
      color: var(--primary);
      text-decoration: none;
      font-weight: 600;
    }
    @media (max-width: 600px) {
      .container { padding: 24px 18px; }
      h1 { font-size: 1.5rem; }
    }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <a href="/" class="brand">
        <span class="brand-icon">S</span> StillFiti
      </a>
      <h1>${title}</h1>
      <div class="meta">Effective Date: November 2026 • Version 1.0</div>
    </div>
    <div class="content">
      ${contentHtml}
    </div>
    <footer>
      &copy; 2026 StillFiti. All rights reserved. • <a href="/privacy">Privacy</a> • <a href="/terms">Terms</a> • <a href="/delete-account">Data Deletion</a>
    </footer>
  </div>
</body>
</html>`;
}

// ─── Privacy Policy ────────────────────────────────────────────────────────────
router.get('/privacy', (req, res) => {
  const content = `
    <p>StillFiti ("we", "our", or "the App") is committed to protecting your privacy and dignity as you navigate your gambling recovery journey. This Privacy Policy details how we handle, process, and safeguard your data.</p>

    <div class="highlight-box">
      <strong>Zero-Data-Selling Guarantee:</strong> StillFiti does not sell, rent, or monetize your personal recovery data, browsing habits, or app usage metrics to any third party or advertiser. Period.
    </div>

    <h2>1. Permissions & Android Core Services Usage</h2>
    <p>StillFiti utilizes specific Android device permissions strictly to enforce user-configured recovery barriers:</p>
    <ul>
      <li><strong>Accessibility Service API (BIND_ACCESSIBILITY_SERVICE):</strong> Used exclusively to detect when a gambling application or restricted content enters the foreground, allowing StillFiti to display the recovery cooloff shield. <em>We do not inspect text inputs, passwords, financial records, or keystrokes.</em></li>
      <li><strong>VpnService (Local Loopback Guard):</strong> Used exclusively to intercept domain name lookups (DNS) on your device and block access to online gambling domains. <em>No browsing traffic is routed to external servers; filtering is performed 100% locally on your device.</em></li>
      <li><strong>Query All Packages (QUERY_ALL_PACKAGES):</strong> Required so that you can view and choose which installed applications on your device you wish to restrict during your recovery focus periods.</li>
    </ul>

    <h2>2. Information We Collect</h2>
    <ul>
      <li><strong>Account Details:</strong> Email address and encrypted password hash (managed via Supabase Auth) when you register an account.</li>
      <li><strong>Recovery Telemetry:</strong> Anonymized streak counters, urge logs, and optional daily mood check-ins stored securely in your private profile.</li>
      <li><strong>Sage AI Conversations:</strong> Messages sent to Sage AI Coach are transmitted over TLS to generate real-time coping guidance and are never retained for AI model training.</li>
    </ul>

    <h2>3. Security & Storage</h2>
    <p>All server communication utilizes HTTPS/TLS encryption. Data is stored in enterprise-grade cloud databases with strict Row-Level Security (RLS) policies ensuring users can only read and write their own data.</p>

    <h2>4. Your Rights & Data Deletion</h2>
    <p>You have the absolute right to access, export, or permanently erase your data at any time. You can trigger complete account deletion inside the app or visit our <a href="/delete-account" style="color: var(--primary); font-weight:600;">Account Deletion Page</a>.</p>

    <h2>5. Contact Us</h2>
    <p>If you have any questions or data concerns, contact our privacy lead directly at: <strong>admin@stillfiti.co.ke</strong>.</p>
  `;
  res.send(renderPage('Privacy Policy', content));
});

// ─── Terms of Service ─────────────────────────────────────────────────────────
router.get('/terms', (req, res) => {
  const content = `
    <p>Welcome to StillFiti. By downloading, accessing, or using StillFiti, you agree to these Terms of Service.</p>

    <div class="highlight-box">
      <strong>Important Medical & Psychological Disclaimer:</strong> StillFiti is a digital self-regulation and accountability companion. It is NOT a clinical healthcare provider, medical diagnosis system, or psychiatric treatment service. If you are experiencing a mental health emergency or severe crisis, please immediately contact emergency services or call 988.
    </div>

    <h2>1. Use of the Service</h2>
    <p>You agree to use StillFiti for lawful personal self-improvement and addiction recovery assistance. You may not attempt to reverse engineer, bypass security barriers, or flood the API infrastructure.</p>

    <h2>2. Sage AI Recovery Companion</h2>
    <p>Sage AI provides automated cognitive-behavioral motivational responses. Sage is not a licensed therapist or physician. Always seek the advice of a qualified healthcare professional with any questions regarding addiction treatment.</p>

    <h2>3. Therapist Directory</h2>
    <p>StillFiti connects users with independent, licensed professional therapists. While we verify credentials upon onboarding, StillFiti does not employ these therapists and is not responsible for independent counseling interactions.</p>

    <h2>4. Termination</h2>
    <p>You may discontinue use and delete your account at any time. We reserve the right to suspend accounts that abuse our platform or engage in malicious API attacks.</p>

    <h2>5. Contact</h2>
    <p>For support inquiries: <strong>support@stillfiti.co.ke</strong> or <strong>admin@stillfiti.co.ke</strong>.</p>
  `;
  res.send(renderPage('Terms of Service', content));
});

// ─── Data Deletion Request (Google Play Compliance) ───────────────────────────
router.get('/delete-account', (req, res) => {
  const content = `
    <p>At StillFiti, you retain complete ownership of your personal information. In accordance with Google Play's User Data policy, you can request full deletion of your account and all associated data.</p>

    <h2>How to Delete Your Account</h2>
    <ol>
      <li><strong>In-App Deletion (Instant):</strong> Open StillFiti &rarr; Profile &rarr; Settings &rarr; Tap <em>"Delete Account"</em>. All associated streak histories, mood logs, and credentials are permanently purged immediately.</li>
      <li><strong>Web Request:</strong> If you cannot access the app, email us at <strong>admin@stillfiti.co.ke</strong> with the subject line <em>"Account Deletion Request"</em> from your registered email address.</li>
    </ol>

    <h2>What Gets Deleted</h2>
    <ul>
      <li>Your user authentication account and profile records</li>
      <li>All streak history, relapse tracking, and urge telemetry</li>
      <li>All therapist inquiry records and active cooloff override logs</li>
    </ul>
    <p>Data is completely erased from our active databases within 48 hours of verification and cannot be restored.</p>
  `;
  res.send(renderPage('Account & Data Deletion Request', content));
});

module.exports = router;
