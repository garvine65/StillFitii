/**
 * StillFiti — Public Landing, Legal, Compliance & Support Routes
 *
 * Pages:
 *   GET /                 — Main Landing Page
 *   GET /about            — About StillFiti, Privacy Architecture & Therapist Onboarding
 *   GET /privacy          — Privacy Policy (Google Play & Kenya DPA 2019 compliant)
 *   GET /terms            — Terms of Service & Medical Disclaimer
 *   GET /delete-account   — Account & Data Deletion (Google Play Data Safety URL)
 *   GET /support          — Help Center, FAQ, Contact Form & Crisis Resources
 *                           (aliases: /help, /contact, /privacy-policy, /terms-of-service)
 *
 * Interactive Endpoints:
 *   POST /api/contact                 — Submit support/partnership inquiry
 *   POST /api/delete-account-request  — Submit web data deletion request
 */

const express = require('express');
const rateLimit = require('express-rate-limit');
const router = express.Router();
const config = require('../config/env');
const { sendEmail } = require('../services/email.service');
const { renderLayout, escapeHtml } = require('../views/layout');

const webFormLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 5,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many submissions. Please wait 15 minutes or email support@stillfiti.co.ke directly.' },
});

function isValidEmail(email) {
  return typeof email === 'string' && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim());
}

function crisisBannerHtml() {
  return `
    <section class="section" id="crisis">
      <div class="container">
        <div class="crisis-banner">
          <div>
            <h3>Need immediate support right now?</h3>
            <p>StillFiti is a recovery companion, not an emergency service. If you feel overwhelmed or in crisis, free confidential support is available 24/7.</p>
          </div>
          <div class="crisis-numbers">
            <div class="crisis-chip">
              <span>Kenya Red Cross</span>
              <strong>Call 1199</strong>
            </div>
            <div class="crisis-chip">
              <span>Befrienders Kenya</span>
              <strong>+254 722 178 177</strong>
            </div>
            <div class="crisis-chip">
              <span>US / International</span>
              <strong>Call or Text 988</strong>
            </div>
          </div>
        </div>
      </div>
    </section>`;
}

// ─── Home Landing Page ────────────────────────────────────────────────────────
router.get('/', (req, res) => {
  const bodyHtml = `
    <section class="hero">
      <div class="container hero-grid">
        <div>
          <span class="eyebrow">Gambling Recovery &amp; Digital Shield</span>
          <h1>Take back control.<br>One calm day at a time.</h1>
          <p class="lead">
            StillFiti combines private, on-device app and gambling site blocking with Sage AI CBT coaching, urge-surfing tools, and verified addiction therapists — built with dignity and zero surveillance.
          </p>
          <div class="btn-row">
            <a href="/about" class="btn btn-primary">How StillFiti Works</a>
            <a href="/support" class="btn btn-secondary">Help &amp; Crisis Support</a>
          </div>
          <div class="trust-pills">
            <span>&#10003; 100% On-Device DNS Shield</span>
            <span>&#10003; 60-Minute Urge Cooloff</span>
            <span>&#10003; Zero Data Sold</span>
          </div>
        </div>

        <div class="preview-card" aria-label="StillFiti App Preview">
          <div class="preview-header">
            <strong style="color: var(--primary-dark);">Your Recovery Space</strong>
            <span class="code-pill">Protected</span>
          </div>
          <div class="streak-box">
            <div class="streak-label">Current Clean Streak</div>
            <div class="streak-num">21 Days</div>
            <div style="font-size: 0.88rem; color: var(--text-muted);">Next milestone: 30 days</div>
            <div class="progress-bar"><div class="progress-fill"></div></div>
          </div>
          <div class="shield-row">
            <div class="mini-status">
              <strong>Web Guard</strong>
              <small>&#9679; Local DNS Active</small>
            </div>
            <div class="mini-status">
              <strong>App Shield</strong>
              <small>&#9679; 60m Cooloff On</small>
            </div>
          </div>
          <div class="sage-preview">
            <div class="sage-preview-tag">Sage AI Coach</div>
            "Urges rise like waves and peak within minutes. Let's pause for a 4-7-8 breath together before making any move."
          </div>
        </div>
      </div>
    </section>

    <section class="section">
      <div class="container">
        <div class="section-heading">
          <h2>Built for moments when willpower isn't enough</h2>
          <p>Recovery needs friction against triggers, fast emotional grounding, and trusted human care in one calm place.</p>
        </div>

        <div class="grid-3">
          <article class="card">
            <div class="icon-badge">&#128737;</div>
            <h3>Web Guard (Local VPN)</h3>
            <p>Blocks betting and gambling domains system-wide using a 100% on-device DNS loopback filter — no browsing traffic ever leaves your phone.</p>
          </article>

          <article class="card">
            <div class="icon-badge">&#9203;</div>
            <h3>App Blocker &amp; Cooloff</h3>
            <p>Intercepts restricted apps with a calm recovery shield and enforces a 60-minute cooloff delay so impulsive urges can pass safely.</p>
          </article>

          <article class="card">
            <div class="icon-badge">&#128172;</div>
            <h3>Sage AI Coach</h3>
            <p>24/7 CBT-grounded recovery companion offering brief, judgment-free reframing, reality testing, and immediate coping steps.</p>
          </article>

          <article class="card">
            <div class="icon-badge">&#127754;</div>
            <h3>Urge Surfing &amp; Toolkit</h3>
            <p>Interactive 3-minute urge timer, 4-7-8 &amp; Box Breathing Space, 5-4-3-2-1 Grounding Kit, Mindful Walk, and Daily Journal.</p>
          </article>

          <article class="card">
            <div class="icon-badge">&#129658;</div>
            <h3>Verified Therapists</h3>
            <p>Browse licensed specialists across gambling, behavioral, and substance recovery, and send confidential inquiries directly.</p>
          </article>

          <article class="card">
            <div class="icon-badge">&#128274;</div>
            <h3>Private by Architecture</h3>
            <p>Row-Level Security, encrypted sessions, optional 4-digit privacy PIN, and instant account deletion rights with zero ad tracking.</p>
          </article>
        </div>
      </div>
    </section>

    <section class="section">
      <div class="container">
        <div class="card-soft">
          <div class="grid-2" style="align-items: center;">
            <div>
              <h2 style="font-family: 'Fraunces', Georgia, serif; font-size: 1.85rem; color: var(--primary-dark); margin-bottom: 12px;">Why permissions stay on your device</h2>
              <p style="color: var(--text-muted); margin-bottom: 16px;">
                Blocking apps and betting sites on Android requires Accessibility and Local VPN permissions. Unlike trackers or commercial VPNs, StillFiti never inspects passwords, keystrokes, messages, or web history.
              </p>
              <a href="/privacy#permissions" class="btn btn-secondary">Read Full Permission Disclosures</a>
            </div>
            <div>
              <ul style="padding-left: 20px; color: var(--primary-dark); font-weight: 500;">
                <li>Local-loopback DNS filtering — zero remote VPN proxy</li>
                <li>Foreground package detection only — no screen reading</li>
                <li>Personal blocklists synced strictly under your user ID</li>
                <li>Full compliance with Google Play Data Safety &amp; Kenya DPA (2019)</li>
              </ul>
            </div>
          </div>
        </div>
      </div>
    </section>

    ${crisisBannerHtml()}
  `;

  res.send(
    renderLayout({
      title: 'StillFiti — Gambling Recovery & Digital Shield Companion',
      activeNav: 'home',
      bodyHtml,
    })
  );
});

// ─── About StillFiti & Therapist Onboarding ───────────────────────────────────
router.get('/about', (req, res) => {
  const bodyHtml = `
    <section class="page-hero">
      <div class="container-narrow">
        <span class="eyebrow">Our Mission</span>
        <h1>Recovery deserves calm technology, not shame.</h1>
        <p class="lead">
          StillFiti was created to help people breaking free from sports betting and online gambling urges rebuild clarity, protect their finances, and stay connected to real support.
        </p>
      </div>
    </section>

    <section class="section" style="padding-top: 12px;">
      <div class="container-narrow">
        <article class="doc-card">
          <h2>Why StillFiti Exists</h2>
          <p>
            Modern betting platforms are engineered for instant, frictionless access — often right from the phone in your pocket. When an urge hits late at night or during a stressful day, willpower alone is frequently outmatched by one-tap notifications and mobile payment rails.
          </p>
          <p>
            Designed with the realities of Kenya and global digital betting in mind, StillFiti restores healthy friction. By combining gentle behavioral delays with evidence-based Cognitive Behavioral Therapy (CBT) exercises and licensed counselors, StillFiti helps turn impulsive moments into space for reflection.
          </p>

          <h2>Privacy-First Architecture</h2>
          <p>People working through recovery deserve absolute confidentiality. StillFiti is engineered around three non-negotiable rules:</p>
          <ul>
            <li><strong>On-device enforcement:</strong> Domain blocking runs via a local loopback VPN interface on your phone. Your DNS queries are checked against your blocklist locally and never logged to third-party servers.</li>
            <li><strong>Minimal telemetry:</strong> We only store what powers your continuity — your account identifier, clean date, personal blocklist items, cooloff timers, and optional mood check-ins.</li>
            <li><strong>Never monetized:</strong> We never sell user data, never run betting ads, and never share recovery status with third parties.</li>
          </ul>

          <h2>Who We Serve</h2>
          <ul>
            <li><strong>Individuals in recovery:</strong> Anyone looking to block betting apps/sites, track clean days, ride out urges, and practice daily grounding.</li>
            <li><strong>Licensed therapists &amp; counselors:</strong> Credentialed professionals specializing in gambling, behavioral, or substance recovery who wish to reach clients safely.</li>
          </ul>

          <div class="highlight-box">
            <strong>Questions or feedback?</strong> Reach our team anytime at <a href="mailto:support@stillfiti.co.ke">support@stillfiti.co.ke</a> or our privacy &amp; compliance lead at <a href="mailto:admin@stillfiti.co.ke">admin@stillfiti.co.ke</a>.
          </div>

          <h2 id="therapists">For Licensed Therapists &amp; Specialists</h2>
          <p>
            Are you a licensed psychologist, counselor, or addiction specialist? Apply below to join the verified StillFiti Therapist Directory. All applicants undergo credential review before profiles go live.
          </p>

          <form id="therapist-apply-form">
            <div class="grid-2">
              <div class="form-group">
                <label for="th-name">Full Name &amp; Credentials *</label>
                <input id="th-name" class="form-control" type="text" placeholder="e.g. Dr. Jane Mwangi, Psy.D." required>
              </div>
              <div class="form-group">
                <label for="th-email">Professional Email *</label>
                <input id="th-email" class="form-control" type="email" placeholder="jane@clinic.co.ke" required>
              </div>
            </div>

            <div class="grid-2">
              <div class="form-group">
                <label for="th-title">Professional Title *</label>
                <input id="th-title" class="form-control" type="text" placeholder="e.g. Clinical Psychologist / Addiction Counselor" required>
              </div>
              <div class="form-group">
                <label for="th-license">License / Registration ID *</label>
                <input id="th-license" class="form-control" type="text" placeholder="e.g. KCPA / Counsellors Board ID" required>
              </div>
            </div>

            <div class="grid-2">
              <div class="form-group">
                <label for="th-phone">Phone / Telehealth Contact</label>
                <input id="th-phone" class="form-control" type="text" placeholder="+254 7XX XXX XXX">
              </div>
              <div class="form-group">
                <label for="th-location">Location / Availability</label>
                <input id="th-location" class="form-control" type="text" placeholder="e.g. Nairobi &amp; Virtual Telehealth">
              </div>
            </div>

            <div class="form-group">
              <label for="th-specialties">Specialties (comma separated)</label>
              <input id="th-specialties" class="form-control" type="text" placeholder="Gambling Addiction, CBT, Behavioral Recovery">
            </div>

            <div class="form-group">
              <label for="th-bio">Short Clinical Bio &amp; Approach</label>
              <textarea id="th-bio" class="form-control" placeholder="Briefly describe your clinical background and recovery approach..."></textarea>
            </div>

            <button type="submit" class="btn btn-primary">Submit Therapist Application</button>
            <div id="therapist-status" class="form-status" role="status" aria-live="polite"></div>
          </form>
        </article>
      </div>
    </section>

    ${crisisBannerHtml()}
  `;

  res.send(
    renderLayout({
      title: 'About StillFiti — Mission, Privacy Architecture & Therapists',
      description: 'Learn about StillFiti, our mission for dignified gambling recovery, how our on-device shield protects privacy, and how licensed therapists can apply.',
      activeNav: 'about',
      bodyHtml,
    })
  );
});

// ─── Privacy Policy ───────────────────────────────────────────────────────────
function handlePrivacy(req, res) {
  const bodyHtml = `
    <section class="page-hero">
      <div class="container-narrow">
        <span class="eyebrow">Legal &amp; Data Safety</span>
        <h1>Privacy Policy</h1>
        <p class="lead">How StillFiti handles, protects, and minimizes your personal and device information.</p>
        <div class="doc-meta">Effective Date: November 2026 &bull; Version 2.0 &bull; Kenya DPA (2019) &amp; Google Play Compliant</div>
      </div>
    </section>

    <section class="section" style="padding-top: 8px;">
      <div class="container-narrow">
        <article class="doc-card">
          <p>
            StillFiti ("we", "our", or "the App") is committed to safeguarding your privacy and dignity throughout your recovery journey. This Privacy Policy explains what data we collect, why specific Android permissions are requested, how data is secured, and how you can erase it at any time.
          </p>

          <div class="highlight-box">
            <strong>Zero-Data-Selling Guarantee:</strong> StillFiti does not sell, rent, trade, or monetize your personal recovery data, blocked websites, app list, or Sage AI conversations to advertisers, data brokers, or third parties.
          </div>

          <h2 id="permissions">1. Prominent Disclosure of Sensitive Android Permissions</h2>
          <p>
            To protect you from impulsive betting triggers, StillFiti relies on specific Android system capabilities. Each permission is opt-in and used strictly for user-configured protection:
          </p>

          <table class="perm-table">
            <thead>
              <tr>
                <th>Permission / API</th>
                <th>Exact Purpose in StillFiti</th>
                <th>What We Never Do</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td><span class="code-pill">BIND_ACCESSIBILITY_SERVICE</span><br><small>StillFiti Shield</small></td>
                <td>Detects only the foreground app package name so the full-screen recovery cooloff shield appears when you open a restricted app.</td>
                <td>Never reads keystrokes, passwords, SMS, bank/M-Pesa balances, notifications, or screen content.</td>
              </tr>
              <tr>
                <td><span class="code-pill">BIND_VPN_SERVICE</span> &amp;<br><span class="code-pill">FOREGROUND_SERVICE_SPECIAL_USE</span><br><small>Web Guard</small></td>
                <td>Creates a local on-device loopback tunnel to intercept DNS lookups and block user-selected or curated gambling domains.</td>
                <td>Never routes your browsing traffic through external proxy servers and never logs websites you visit.</td>
              </tr>
              <tr>
                <td><span class="code-pill">QUERY_ALL_PACKAGES</span> &amp;<br><span class="code-pill">PACKAGE_USAGE_STATS</span></td>
                <td>Lists installed applications in the App Blocker UI so you can choose which apps to restrict and enforce active protection.</td>
                <td>Never uploads your full installed-app inventory for profiling, marketing, or analytics.</td>
              </tr>
              <tr>
                <td><span class="code-pill">RECEIVE_BOOT_COMPLETED</span></td>
                <td>Automatically restarts your enabled Web Guard and App Shield barriers after your phone restarts.</td>
                <td>Never runs unrelated background tasks or tracking beacons.</td>
              </tr>
            </tbody>
          </table>

          <h2>2. Information We Collect</h2>
          <ul>
            <li><strong>Account Information:</strong> Email address, chosen display name, and encrypted password hash (managed via Supabase Auth) when you register.</li>
            <li><strong>Recovery Continuity Data:</strong> Your sobriety/clean start date, personal blocked domains/apps you sync, 60-minute cooloff override timestamps, and optional mood check-in emojis.</li>
            <li><strong>Optional Privacy PIN:</strong> If you enable an app PIN, it is hashed using <span class="code-pill">bcrypt</span> before storage; we never store plaintext PINs.</li>
            <li><strong>Sage AI Coach Messages:</strong> Text you type into Sage AI is transmitted over TLS to our backend and routed to our AI inference providers (Groq / Google Gemini) solely to generate real-time CBT-based support responses. Prompts are not sold or used by StillFiti to train public models.</li>
            <li><strong>Therapist Inquiries &amp; Applications:</strong> If you submit an inquiry to a therapist or apply as a practitioner, we store your submitted contact details and message so the request can be fulfilled.</li>
          </ul>

          <h2>3. Data Security &amp; Encryption</h2>
          <ul>
            <li>All network communication between the StillFiti app, website, and API server is encrypted in transit via HTTPS/TLS.</li>
            <li>Cloud records are protected in PostgreSQL (Supabase) using strict Row-Level Security (RLS) policies and authenticated JWT sessions.</li>
            <li>Session tokens on your mobile device are stored using Android EncryptedSharedPreferences (<span class="code-pill">FlutterSecureStorage</span>).</li>
          </ul>

          <h2>4. Data Retention &amp; Your Rights</h2>
          <p>
            You retain full ownership of your data. In alignment with the Kenya Data Protection Act (2019) and Google Play User Data policies, you have the right to access, correct, or permanently delete your data.
          </p>
          <p>
            You can submit a permanent deletion request anytime at <a href="/delete-account">stillfiti.co.ke / Account &amp; Data Deletion</a> or by emailing <strong>admin@stillfiti.co.ke</strong>. Verified deletion requests are purged from active systems within 48 hours.
          </p>

          <h2>5. Age Requirement (18+)</h2>
          <p>
            StillFiti is intended for individuals aged 18 years and older seeking self-regulation and gambling addiction recovery support. We do not knowingly collect personal information from minors under 18.
          </p>

          <h2>6. Contact Our Privacy Lead</h2>
          <p>
            For privacy questions, data access requests, or regulatory inquiries, email <a href="mailto:admin@stillfiti.co.ke"><strong>admin@stillfiti.co.ke</strong></a>.
          </p>
        </article>
      </div>
    </section>
  `;

  res.send(
    renderLayout({
      title: 'Privacy Policy — StillFiti',
      description: 'StillFiti Privacy Policy covering Android AccessibilityService, local DNS VpnService, Supabase security, Sage AI handling, and data deletion rights.',
      activeNav: 'privacy',
      bodyHtml,
    })
  );
}
router.get('/privacy', handlePrivacy);
router.get('/privacy-policy', handlePrivacy);

// ─── Terms of Service ─────────────────────────────────────────────────────────
function handleTerms(req, res) {
  const bodyHtml = `
    <section class="page-hero">
      <div class="container-narrow">
        <span class="eyebrow">Legal Terms</span>
        <h1>Terms of Service</h1>
        <p class="lead">Please read these terms carefully before using the StillFiti mobile application or website.</p>
        <div class="doc-meta">Effective Date: November 2026 &bull; Version 2.0</div>
      </div>
    </section>

    <section class="section" style="padding-top: 8px;">
      <div class="container-narrow">
        <article class="doc-card">
          <p>
            Welcome to StillFiti. By creating an account, downloading, or using the StillFiti mobile app or website, you agree to be bound by these Terms of Service and our <a href="/privacy">Privacy Policy</a>.
          </p>

          <div class="warning-box">
            <strong>Important Medical &amp; Crisis Disclaimer:</strong> StillFiti is a digital self-regulation and recovery companion. It is <strong>NOT</strong> a hospital, psychiatric clinic, licensed medical device, or emergency crisis service. If you are experiencing severe distress, self-harm thoughts, or a mental health emergency, stop using the app and immediately contact emergency services (<strong>1199</strong> in Kenya, <strong>988</strong> in the US, or your local emergency number).
          </div>

          <h2>1. Eligibility &amp; Account Responsibility</h2>
          <p>
            You must be at least 18 years old (or the legal age of majority in your jurisdiction) to use StillFiti. You are responsible for maintaining the confidentiality of your login credentials and optional privacy PIN.
          </p>

          <h2>2. Self-Control Shields &amp; Cooloff Timers</h2>
          <p>
            Features such as Web Guard, App Blocker, and the 60-minute cooloff override are voluntary self-regulation tools configured by you. StillFiti provides these barriers in good faith to support impulse control, but cannot guarantee 100% circumvention prevention across every device manufacturer, browser, or operating system update.
          </p>

          <h2>3. Sage AI Recovery Coach</h2>
          <p>
            Sage AI provides automated motivational and Cognitive Behavioral Therapy (CBT)-inspired responses. Sage is an artificial intelligence system — not a human counselor, psychologist, or doctor — and may occasionally generate imperfect responses. Do not rely on AI output as clinical diagnosis or medical advice.
          </p>

          <h2>4. Independent Therapist Directory</h2>
          <p>
            StillFiti lists independent licensed therapists for informational and referral convenience. While we take reasonable steps to verify submitted license numbers during onboarding, StillFiti does not employ listed clinicians and is not liable for independent therapy sessions, fees, scheduling, or clinical outcomes outside the app.
          </p>

          <h2>5. Acceptable Use</h2>
          <p>You agree not to:</p>
          <ul>
            <li>Attempt to bypass rate limits, scrape API endpoints, or disrupt service availability;</li>
            <li>Submit fraudulent therapist credentials, spam inquiries, or abusive content;</li>
            <li>Reverse-engineer, decompile, or redistribute StillFiti services unlawfully.</li>
          </ul>

          <h2>6. Termination &amp; Deletion</h2>
          <p>
            You may stop using StillFiti and request full account deletion at any time via our <a href="/delete-account">Account &amp; Data Deletion page</a>. We reserve the right to suspend accounts involved in API abuse, harassment, or fraudulent activity.
          </p>

          <h2>7. Limitation of Liability</h2>
          <p>
            To the fullest extent permitted by applicable law, StillFiti is provided on an "as-is" and "as-available" basis without warranties of any kind. StillFiti and its creators are not liable for financial losses resulting from gambling activity, device incompatibilities, or service downtime.
          </p>

          <h2>8. Contact Us</h2>
          <p>
            Questions regarding these Terms can be sent to <a href="mailto:support@stillfiti.co.ke"><strong>support@stillfiti.co.ke</strong></a> or <a href="mailto:admin@stillfiti.co.ke"><strong>admin@stillfiti.co.ke</strong></a>.
          </p>
        </article>
      </div>
    </section>

    ${crisisBannerHtml()}
  `;

  res.send(
    renderLayout({
      title: 'Terms of Service — StillFiti',
      description: 'StillFiti Terms of Service, medical disclaimer, Sage AI limitations, therapist directory terms, and acceptable use.',
      activeNav: 'terms',
      bodyHtml,
    })
  );
}
router.get('/terms', handleTerms);
router.get('/terms-of-service', handleTerms);

// ─── Account & Data Deletion (Google Play Data Safety URL) ────────────────────
router.get('/delete-account', (req, res) => {
  const bodyHtml = `
    <section class="page-hero">
      <div class="container-narrow">
        <span class="eyebrow">User Data Control</span>
        <h1>Account &amp; Data Deletion</h1>
        <p class="lead">Request permanent deletion of your StillFiti account and all associated recovery records.</p>
        <div class="doc-meta">Google Play Data Safety Compliance &bull; Processed within 48 hours</div>
      </div>
    </section>

    <section class="section" style="padding-top: 8px;">
      <div class="container-narrow">
        <article class="doc-card">
          <h2>What Gets Permanently Deleted</h2>
          <p>When your account deletion request is verified and processed, StillFiti permanently erases all data linked to your identity from our production databases:</p>
          <ul>
            <li><strong>Authentication &amp; Profile:</strong> Your email, username, hashed password, and optional hashed PIN.</li>
            <li><strong>Recovery Telemetry:</strong> Your clean start date, streak resets, and mood check-in history.</li>
            <li><strong>Shield &amp; Override Records:</strong> Personal custom blocked apps/domains and cooloff override history.</li>
            <li><strong>Inquiry Records:</strong> Any therapist inquiry records associated with your user ID or email.</li>
          </ul>

          <div class="highlight-box">
            <strong>Zero Residual Tracking:</strong> Local preferences stored only on your Android phone (such as offline journal notes) can also be cleared anytime by uninstalling the StillFiti app or clearing app storage in Android Settings.
          </div>

          <h2>Submit a Web Deletion Request</h2>
          <p>Enter the email address registered with your StillFiti account below. Our privacy team (<a href="mailto:admin@stillfiti.co.ke">admin@stillfiti.co.ke</a>) will verify ownership and purge all associated cloud records within 48 hours.</p>

          <form id="delete-account-form">
            <div class="form-group">
              <label for="delete-email">Registered Email Address *</label>
              <input id="delete-email" class="form-control" type="email" placeholder="you@example.com" required>
            </div>

            <div class="form-group">
              <label for="delete-reason">Reason for leaving (optional)</label>
              <textarea id="delete-reason" class="form-control" placeholder="Optional feedback to help us improve StillFiti..."></textarea>
            </div>

            <div class="form-group">
              <label for="delete-confirm">Type <strong>DELETE</strong> to confirm *</label>
              <input id="delete-confirm" class="form-control" type="text" placeholder="DELETE" required>
            </div>

            <button type="submit" class="btn btn-danger">Submit Deletion Request</button>
            <div id="delete-status" class="form-status" role="status" aria-live="polite"></div>
          </form>

          <h2>Alternative Method</h2>
          <p>
            You may also email <a href="mailto:admin@stillfiti.co.ke?subject=Account%20Deletion%20Request"><strong>admin@stillfiti.co.ke</strong></a> directly from your registered email address with the subject line <em>"Account Deletion Request"</em>.
          </p>
        </article>
      </div>
    </section>
  `;

  res.send(
    renderLayout({
      title: 'Account & Data Deletion — StillFiti',
      description: 'Request permanent deletion of your StillFiti account and associated recovery data.',
      activeNav: 'delete',
      bodyHtml,
    })
  );
});

// ─── Help Center, FAQ, Contact & Crisis Support ───────────────────────────────
function handleSupport(req, res) {
  const bodyHtml = `
    <section class="page-hero">
      <div class="container-narrow">
        <span class="eyebrow">Support &amp; Resources</span>
        <h1>Help Center &amp; Crisis Support</h1>
        <p class="lead">Answers about StillFiti shields, Sage AI, troubleshooting, direct contact, and 24/7 crisis lines.</p>
      </div>
    </section>

    <section class="section" style="padding-top: 8px;">
      <div class="container-narrow">
        <article class="doc-card">
          <h2>Frequently Asked Questions</h2>
          <div class="faq-list">
            <details class="faq-item" open>
              <summary>Why does Web Guard ask for an Android VPN connection?</summary>
              <p>Android requires the VpnService API for any app to filter domain requests system-wide across browsers. StillFiti runs a 100% local loopback DNS filter on your phone — it never sends your browsing traffic to remote VPN servers and does not slow down normal internet use.</p>
            </details>

            <details class="faq-item">
              <summary>Why does App Blocker need Accessibility permission?</summary>
              <p>StillFiti Shield uses Android's Accessibility service strictly to detect when a blocked gambling app comes to the foreground so it can display the protection shield. It cannot and does not read passwords, messages, or financial transactions.</p>
            </details>

            <details class="faq-item">
              <summary>How does the 60-minute cooloff override work?</summary>
              <p>When you try to remove protection from an app or site, StillFiti starts a 60-minute countdown timer. Most gambling urges peak and subside within 15–30 minutes, giving you space to cancel the override and keep your streak safe.</p>
            </details>

            <details class="faq-item">
              <summary>Why did login or Sage AI take ~30 seconds the first time?</summary>
              <p>When our cloud API server wakes up after a quiet period, the initial connection can take 20–45 seconds. Once awake, Sage AI and therapist listings respond within a couple of seconds.</p>
            </details>

            <details class="faq-item">
              <summary>How can I join as a verified therapist?</summary>
              <p>Visit our <a href="/about#therapists">Therapist Application form on the About page</a> and submit your clinical credentials and registration number for verification.</p>
            </details>

            <details class="faq-item">
              <summary>How do I delete my account and recovery data?</summary>
              <p>Visit our <a href="/delete-account">Account &amp; Data Deletion page</a> or email admin@stillfiti.co.ke from your registered email address.</p>
            </details>
          </div>

          <h2>Send a Support Message</h2>
          <p>Need technical help, want to report a gambling site/app to add to our global blocklist, or have a partnership question? Message us below.</p>

          <form id="support-form">
            <div class="grid-2">
              <div class="form-group">
                <label for="contact-name">Your Name *</label>
                <input id="contact-name" class="form-control" type="text" placeholder="Your name" required>
              </div>
              <div class="form-group">
                <label for="contact-email">Email Address *</label>
                <input id="contact-email" class="form-control" type="email" placeholder="you@example.com" required>
              </div>
            </div>

            <div class="form-group">
              <label for="contact-topic">Topic</label>
              <select id="contact-topic" class="form-control">
                <option value="General Support">General App Support</option>
                <option value="Suggest Blocked Site/App">Suggest Gambling Site or App to Block</option>
                <option value="Bug Report">Technical Issue / Bug Report</option>
                <option value="Therapist Partnership">Therapist Directory Inquiry</option>
                <option value="Privacy & Security">Privacy &amp; Security Question</option>
              </select>
            </div>

            <div class="form-group">
              <label for="contact-message">Message *</label>
              <textarea id="contact-message" class="form-control" placeholder="How can we help?" required></textarea>
            </div>

            <button type="submit" class="btn btn-primary">Send Message</button>
            <div id="support-status" class="form-status" role="status" aria-live="polite"></div>
          </form>

          <h2>Direct Email Contacts</h2>
          <ul>
            <li><strong>User Support &amp; Blocklist Requests:</strong> <a href="mailto:support@stillfiti.co.ke">support@stillfiti.co.ke</a></li>
            <li><strong>Privacy, Legal &amp; Therapist Verification:</strong> <a href="mailto:admin@stillfiti.co.ke">admin@stillfiti.co.ke</a></li>
          </ul>
        </article>
      </div>
    </section>

    ${crisisBannerHtml()}
  `;

  res.send(
    renderLayout({
      title: 'Help Center & Crisis Support — StillFiti',
      description: 'Get help with StillFiti shields, submit support questions, suggest blocked betting domains, or access 24/7 crisis support.',
      activeNav: 'support',
      bodyHtml,
    })
  );
}
router.get('/support', handleSupport);
router.get('/help', handleSupport);
router.get('/contact', handleSupport);

// ─── Interactive Form Handlers ────────────────────────────────────────────────
router.post('/contact', webFormLimiter, async (req, res) => {
  try {
    const { name, email, topic, message } = req.body || {};
    if (!name || !isValidEmail(email) || !message || !String(message).trim()) {
      return res.status(400).json({ error: 'Valid name, email, and message are required.' });
    }
    if (String(message).length > 3000) {
      return res.status(400).json({ error: 'Message must be under 3000 characters.' });
    }

    const adminEmail = config.ADMIN_EMAIL || 'admin@stillfiti.co.ke';
    const cleanTopic = escapeHtml(topic || 'General Support');
    const cleanName = escapeHtml(name.trim());
    const cleanEmail = escapeHtml(email.trim());
    const cleanMsg = escapeHtml(message.trim());

    console.log(`[Web Support] From: ${cleanEmail} | Topic: ${cleanTopic}`);

    await sendEmail(
      adminEmail,
      `[StillFiti Support] ${cleanTopic} — ${cleanName}`,
      `Topic: ${cleanTopic}\nFrom: ${cleanName} (${cleanEmail})\n\nMessage:\n${message.trim()}`,
      `<p><strong>StillFiti Web Support Inquiry</strong></p>
       <p><strong>Topic:</strong> ${cleanTopic}<br/>
       <strong>Name:</strong> ${cleanName}<br/>
       <strong>Email:</strong> ${cleanEmail}</p>
       <p><strong>Message:</strong><br/>${cleanMsg.replace(/\n/g, '<br/>')}</p>`
    );

    res.status(201).json({
      success: true,
      message: 'Your message has been sent. Our team will respond to your email shortly.',
    });
  } catch (err) {
    console.error('[Web Support] Error:', err);
    res.status(500).json({ error: 'Unable to process inquiry right now.' });
  }
});

router.post('/delete-account-request', webFormLimiter, async (req, res) => {
  try {
    const { email, reason, confirmText } = req.body || {};
    if (!isValidEmail(email)) {
      return res.status(400).json({ error: 'Please enter a valid registered email address.' });
    }
    if (String(confirmText || '').trim().toUpperCase() !== 'DELETE') {
      return res.status(400).json({ error: 'Please type DELETE to confirm your request.' });
    }

    const adminEmail = config.ADMIN_EMAIL || 'admin@stillfiti.co.ke';
    const cleanEmail = escapeHtml(email.trim().toLowerCase());
    const cleanReason = escapeHtml((reason || 'Not provided').trim());

    console.log(`[Account Deletion Request] Email: ${cleanEmail}`);

    await sendEmail(
      adminEmail,
      `[URGENT] Account Deletion Request: ${cleanEmail}`,
      `Account & Data Deletion Request\nEmail: ${cleanEmail}\nReason: ${reason || 'Not provided'}\nRequested At: ${new Date().toISOString()}`,
      `<p><strong>Account &amp; Data Deletion Request (Web Form)</strong></p>
       <p><strong>Registered Email:</strong> ${cleanEmail}<br/>
       <strong>Reason:</strong> ${cleanReason}<br/>
       <strong>Timestamp:</strong> ${new Date().toISOString()}</p>
       <p>Please verify ownership and purge associated records in Supabase Auth &amp; Postgres within 48 hours.</p>`
    );

    res.status(201).json({
      success: true,
      message: 'Deletion request received. Once verified, all cloud data linked to your email will be permanently erased within 48 hours.',
    });
  } catch (err) {
    console.error('[Delete Account Request] Error:', err);
    res.status(500).json({ error: 'Unable to submit deletion request right now.' });
  }
});

module.exports = router;
