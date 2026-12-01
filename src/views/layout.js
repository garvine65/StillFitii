/**
 * Shared HTML Layout for StillFiti Public Landing, Legal, and Support Pages
 */

function escapeHtml(str) {
  if (!str) return '';
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#039;');
}

function renderLayout({
  title,
  description = 'StillFiti is a dignified gambling recovery companion with on-device app & web blocking, Sage AI CBT coaching, urge-surfing tools, and verified therapists.',
  activeNav = '',
  bodyHtml = '',
}) {
  const navItem = (href, label, key) =>
    `<a href="${href}" class="${activeNav === key ? 'active' : ''}">${label}</a>`;

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${escapeHtml(title)}</title>
  <meta name="description" content="${escapeHtml(description)}">
  <meta name="theme-color" content="#4E6752">
  <link rel="icon" type="image/png" href="/logo.png">
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
  <link href="https://fonts.googleapis.com/css2?family=Fraunces:opsz,wght@9..144,500;9..144,600&family=Plus+Jakarta+Sans:wght@400;500;600;700&display=swap" rel="stylesheet">
  <link rel="stylesheet" href="/styles.css">
</head>
<body>
  <header class="site-header">
    <div class="container nav-inner">
      <a href="/" class="brand">
        <img src="/logo.png" alt="StillFiti Logo" class="brand-logo">
        <span>StillFiti</span>
      </a>

      <nav class="nav-links" aria-label="Primary Navigation">
        ${navItem('/', 'Home', 'home')}
        ${navItem('/about', 'About', 'about')}
        ${navItem('/support', 'Help & Crisis', 'support')}
        ${navItem('/privacy', 'Privacy', 'privacy')}
        ${navItem('/terms', 'Terms', 'terms')}
        <a href="/delete-account" class="nav-cta">Data Deletion</a>
      </nav>

      <button id="mobile-menu-btn" class="mobile-menu-btn" type="button" aria-label="Toggle Menu" aria-expanded="false">&#9776;</button>
    </div>

    <nav id="mobile-drawer" class="mobile-drawer" aria-label="Mobile Navigation">
      ${navItem('/', 'Home', 'home')}
      ${navItem('/about', 'About StillFiti', 'about')}
      ${navItem('/support', 'Help Center & Crisis Support', 'support')}
      ${navItem('/privacy', 'Privacy Policy', 'privacy')}
      ${navItem('/terms', 'Terms of Service', 'terms')}
      ${navItem('/delete-account', 'Account & Data Deletion', 'delete')}
    </nav>
  </header>

  <main>
    ${bodyHtml}
  </main>

  <footer class="site-footer">
    <div class="container">
      <div class="footer-grid">
        <div class="footer-col">
          <a href="/" class="brand" style="margin-bottom: 12px;">
            <img src="/logo.png" alt="StillFiti Logo" class="brand-logo">
            <span>StillFiti</span>
          </a>
          <p>A calm, private recovery companion helping people break free from gambling urges through on-device protection, CBT tools, and human support.</p>
        </div>

        <div class="footer-col">
          <h4>Explore</h4>
          <ul>
            <li><a href="/">Home</a></li>
            <li><a href="/about">About &amp; Mission</a></li>
            <li><a href="/about#therapists">For Therapists</a></li>
            <li><a href="/support">Help Center &amp; FAQ</a></li>
          </ul>
        </div>

        <div class="footer-col">
          <h4>Compliance</h4>
          <ul>
            <li><a href="/privacy">Privacy Policy</a></li>
            <li><a href="/terms">Terms of Service</a></li>
            <li><a href="/delete-account">Account &amp; Data Deletion</a></li>
            <li><a href="/privacy#permissions">Android Permissions</a></li>
          </ul>
        </div>

        <div class="footer-col">
          <h4>Contact &amp; Crisis</h4>
          <ul>
            <li><a href="mailto:support@stillfiti.co.ke">support@stillfiti.co.ke</a></li>
            <li><a href="mailto:admin@stillfiti.co.ke">admin@stillfiti.co.ke</a></li>
            <li><a href="/support#crisis">Kenya Red Cross: 1199</a></li>
            <li><a href="/support#crisis">Befrienders: +254 722 178 177</a></li>
          </ul>
        </div>
      </div>

      <div class="footer-bottom">
        <span>&copy; 2026 StillFiti. Built for dignity, privacy, and recovery.</span>
        <span>Not a medical provider &bull; In crisis, call 1199 (KE) or 988 (US)</span>
      </div>
    </div>
  </footer>

  <script src="/site.js"></script>
</body>
</html>`;
}

module.exports = { renderLayout, escapeHtml };
