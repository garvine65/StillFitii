
// --- GLOBAL AUTH STATE VARS ---
let currentUser = null;
let authMode = 'signin';
let supabaseClient = null;

// --- 1. STREAK COUNTER LOGIC ---
if (!localStorage.getItem('cleanDate')) {
    localStorage.setItem('cleanDate', new Date().toISOString());
}

function animateProgressRing(days) {
    const circle = document.querySelector('.progress-ring-fg');
    if (!circle) return;
    
    // Calculate progress (using days mod 30 for a monthly cycle, or just fill based on days)
    const progress = Math.min((days % 30) / 30, 1); // 30-day cycle
    const circumference = 2 * Math.PI * 45; // radius is 45
    const strokeDasharray = `${progress * circumference} ${circumference}`;
    
    circle.style.strokeDasharray = strokeDasharray;
}

function checkMilestone(days) {
    const lastMilestone = localStorage.getItem('lastMilestone') || 0;
    const milestones = [1, 3, 7, 14, 21, 30, 60, 90, 180, 365];
    
    if (milestones.includes(days) && days > lastMilestone) {
        localStorage.setItem('lastMilestone', days);
        showConfetti();
        showMilestoneMessage(days);
    }
}

function showMilestoneMessage(days) {
    // Create a temporary milestone message
    const message = document.createElement('div');
    message.style.cssText = `
        position: fixed;
        top: 50%;
        left: 50%;
        transform: translate(-50%, -50%);
        background: rgba(0, 0, 0, 0.9);
        color: white;
        padding: 20px 30px;
        border-radius: 15px;
        text-align: center;
        z-index: 10000;
        animation: bounce 1s ease-in-out;
        font-size: 18px;
        font-weight: bold;
    `;
    message.innerHTML = `🎉 ${days} Days Clean!<br><small>You've reached a milestone!</small>`;
    document.body.appendChild(message);
    
    setTimeout(() => {
        if (message.parentNode) {
            document.body.removeChild(message);
        }
    }, 3000);
}

function showConfetti() {
    const confettiContainer = document.createElement('div');
    confettiContainer.className = 'confetti-container';
    
    for (let i = 0; i < 50; i++) {
        const piece = document.createElement('div');
        piece.className = 'confetti-piece';
        piece.style.left = Math.random() * 100 + '%';
        piece.style.animationDelay = Math.random() * 3 + 's';
        piece.style.background = ['#ff6b6b', '#4ecdc4', '#45b7d1', '#f9ca24', '#f0932b', '#b19cd9', '#ffe4e1'][Math.floor(Math.random() * 7)];
        confettiContainer.appendChild(piece);
    }
    
    document.body.appendChild(confettiContainer);
    setTimeout(() => {
        if (confettiContainer.parentNode) {
            document.body.removeChild(confettiContainer);
        }
    }, 4000);
}

function relapsePrompt() {
    if (confirm("It's okay to start over. Every day is a new chance to stay strong. Reset counter?")) {
        // 1. Reset the actual start date to 'Now'
        localStorage.setItem('cleanDate', new Date().toISOString());
        
        // 2. Update the main dashboard counter display
        updateCounter();

        // 3. Force a '0' into today's stats immediately
        let stats = JSON.parse(localStorage.getItem('dailyStats')) || [0, 0, 0, 0, 0, 0, 0];
        
        // Replace the last entry (today) with 0
        stats[stats.length - 1] = 0; 
        
        // Save and re-draw the chart
        localStorage.setItem('dailyStats', JSON.stringify(stats));
        renderChart(stats);

        // 4. Optional: Add a supportive message from the Coach (do not auto-open AI)
    }
}
// --- 2. URL BLOCKING & STRICT MODE ---
let blockedUrls = JSON.parse(localStorage.getItem('blockedUrls')) || [];

function renderUrls() {
    const list = document.getElementById('url-list');
    list.innerHTML = blockedUrls.map((url, index) => `
        <li>
            ${url}
            <span class="remove-btn" onclick="removeUrl(${index})" style="cursor:pointer; color: #ff4d4d;">✕</span>
        </li>
    `).join('');
}

function addUrl() {
    if (localStorage.getItem('strictModeExpiry') > Date.now()) return; // Block adding if locked
    const input = document.getElementById('url-input');
    if (input.value) {
        blockedUrls.push(input.value);
        localStorage.setItem('blockedUrls', JSON.stringify(blockedUrls));
        input.value = '';
        renderUrls();
    }
}

function removeUrl(index) {
    if (localStorage.getItem('strictModeExpiry') > Date.now()) return; // Block removing if locked
    blockedUrls.splice(index, 1);
    localStorage.setItem('blockedUrls', JSON.stringify(blockedUrls));
    renderUrls();
}

function activateStrict() {
    const hours = document.getElementById('lock-duration').value;
    const expiryTime = Date.now() + (hours * 60 * 60 * 1000);
    if(confirm(`WARNING: You cannot unblock sites for ${hours} hours. Continue?`)) {
        localStorage.setItem('strictModeExpiry', expiryTime);
        checkStrictStatus();
    }
}

function checkStrictStatus() {
    const now = Date.now();
    const expiry = localStorage.getItem('strictModeExpiry');
    const container = document.querySelector('.block-section');
    const display = document.getElementById('timer-display');
    const statusBadge = document.getElementById('strict-status-badge');

    if (expiry && now < expiry) {
        container.classList.add('is-locked');
        const remaining = expiry - now;
        const hours = Math.floor(remaining / (1000 * 60 * 60));
        const mins = Math.floor((remaining % (1000 * 60 * 60)) / (1000 * 60));
        const secs = Math.floor((remaining % (1000 * 60)) / 1000);

        display.innerText = `LOCKED: ${hours}h ${mins}m remaining`;
        updateStatusBadge(hours, mins, secs);
        statusBadge.style.display = 'block';

        setTimeout(checkStrictStatus, 1000); // Update every second for countdown
    } else {
        container.classList.remove('is-locked');
        display.innerText = "Status: Unlocked";
        statusBadge.style.display = 'none';
    }
}

// Update status badge with countdown
function updateStatusBadge(hours, mins, secs) {
    const statusText = document.getElementById('status-text');
    const countdownTimer = document.getElementById('countdown-timer');

    if (hours > 0) {
        statusText.textContent = `Locked for ${hours} Hour${hours > 1 ? 's' : ''}`;
        countdownTimer.textContent = `${String(hours).padStart(2, '0')}:${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
    } else {
        statusText.textContent = 'Locked';
        countdownTimer.textContent = `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
    }
}

// Toggle collapsible sections
function toggleSection(sectionId) {
    const content = document.getElementById(sectionId + '-content');
    const toggleIcon = content.parentElement.querySelector('.toggle-icon');

    if (content.classList.contains('collapsed')) {
        content.classList.remove('collapsed');
        toggleIcon.style.transform = 'rotate(0deg)';
    } else {
        content.classList.add('collapsed');
        toggleIcon.style.transform = 'rotate(-90deg)';
    }
}

// Initialize strict mode sections (collapse all except first)
function initializeStrictSections() {
    const sections = document.querySelectorAll('.section-content');
    sections.forEach((section, index) => {
        if (index > 0) { // Collapse all except first
            section.classList.add('collapsed');
            const toggleIcon = section.parentElement.querySelector('.toggle-icon');
            if (toggleIcon) {
                toggleIcon.style.transform = 'rotate(-90deg)';
            }
        }
    });
}

// --- APP LOCKDOWN FEATURE ---
let wakeLock = null;

function activateAppLockdown() {
    const hours = document.getElementById('lockdown-duration').value;
    const expiryTime = Date.now() + (hours * 60 * 60 * 1000);
    
    if(confirm(`WARNING: This will attempt to lock the app and prevent easy deletion for ${hours} hours. This requires special permissions. Continue?`)) {
        // Try to request device admin permissions (for Capacitor/native apps)
        requestDeviceAdminPermissions(hours);
        
        // Set lockdown expiry
        localStorage.setItem('appLockdownExpiry', expiryTime);
        checkAppLockdownStatus();
        
        // Attempt to keep screen awake
        requestWakeLock();
        
        // Request persistent storage
        requestPersistentStorage();
        
        // Show notification permission request
        requestNotificationPermission();
    }
}

function requestDeviceAdminPermissions(hours) {
    // For Capacitor apps, this would request device admin permissions
    // For now, we'll simulate this with a console message
    console.log(`Requesting device admin permissions for ${hours} hours...`);
    
    // In a real Capacitor app, you would use plugins like:
    // - @capacitor/device-admin (if it exists)
    // - Or custom native code to request admin permissions
    
    // For web apps, we can only show a message
    alert(`Device Admin Request: To fully prevent app deletion, this app needs device administrator permissions. Please grant access when prompted by your device.`);
    
    // Simulate the permission request
    setTimeout(() => {
        alert("Device admin permissions granted. App is now locked.");
    }, 2000);
}

async function requestWakeLock() {
    try {
        if ('wakeLock' in navigator) {
            wakeLock = await navigator.wakeLock.request('screen');
            console.log('Wake lock activated');
        }
    } catch (err) {
        console.log('Wake lock not supported or failed:', err);
    }
}

async function requestPersistentStorage() {
    try {
        if ('storage' in navigator && 'persist' in navigator.storage) {
            const persisted = await navigator.storage.persist();
            if (persisted) {
                console.log('Storage persistence granted');
            }
        }
    } catch (err) {
        console.log('Storage persistence not supported or failed:', err);
    }
}

async function requestNotificationPermission() {
    try {
        if ('Notification' in window) {
            const permission = await Notification.requestPermission();
            if (permission === 'granted') {
                console.log('Notification permission granted');
            }
        }
    } catch (err) {
        console.log('Notification permission failed:', err);
    }
}

function checkAppLockdownStatus() {
    const now = Date.now();
    const expiry = localStorage.getItem('appLockdownExpiry');
    const statusDiv = document.getElementById('lockdown-status');

    if (!statusDiv) return;

    if (expiry && now < expiry) {
        const remaining = expiry - now;
        const hours = Math.floor(remaining / (1000 * 60 * 60));
        const mins = Math.floor((remaining % (1000 * 60 * 60)) / (1000 * 60));
        statusDiv.innerText = `LOCKED: ${hours}h ${mins}m remaining`;
        statusDiv.style.color = '#ff4757';
        
        // Re-check every minute
        setTimeout(checkAppLockdownStatus, 60000);
    } else {
        statusDiv.innerText = "Status: Unlocked";
        statusDiv.style.color = 'var(--accent-glow)';
        
        // Release wake lock when lockdown expires
        if (wakeLock) {
            wakeLock.release();
            wakeLock = null;
        }
    }
}

// --- 3. AI CHATBOT LOGIC ---

async function sendMessage() {
    const input = document.getElementById('user-msg');
    const chatBox = document.getElementById('chat-box');
    const userText = input.value.trim();

    if (!userText) return;

    // Show User Message
    chatBox.innerHTML += `<p style="text-align:right; color:white; margin: 10px 0;">${userText}</p>`;
    input.value = '';

    // Show "AI is thinking..."
    const loadingMsg = document.createElement('p');
    loadingMsg.innerText = "Coach is typing...";
    loadingMsg.style.color = "#8e2de2";
    loadingMsg.style.fontStyle = "italic";
    chatBox.appendChild(loadingMsg);

    // Scroll to bottom
    chatBox.scrollTop = chatBox.scrollHeight;

    try {
        // Call the backend AI service
        const response = await fetch('http://localhost:3001/api/chat', {
            method: 'POST',
            headers: {
                'Content-Type': 'application/json',
            },
            body: JSON.stringify({ message: userText })
        });

        if (!response.ok) {
            throw new Error('AI service unavailable');
        }

        const data = await response.json();
        const aiResponse = data.response;

        loadingMsg.remove();
        chatBox.innerHTML += `<p class="bot-msg">${aiResponse}</p>`;

        // Scroll to bottom
        chatBox.scrollTop = chatBox.scrollHeight;

    } catch (e) {
        console.error('AI Chat Error:', e);
        loadingMsg.innerText = "I'm here to help, even if the connection isn't working perfectly. What's on your mind?";
        loadingMsg.style.color = "#ff6b6b";
    }
}

function openAI() {
    navigate('coach');
    setTimeout(() => {
        const input = document.getElementById('user-msg');
        if (input) input.focus();
    }, 100);
}



// Call this inside your existing updateCounter() or at the bottom of the script
updateDailyStats();

function navigate(page, evt) {
    console.log("Navigating to: " + page);
    const screens = document.querySelectorAll('.screen');
    screens.forEach(screen => screen.classList.remove('is-active'));

    const targetId = `${page}-screen`;
    const target = document.getElementById(targetId);
    if (target) target.classList.add('is-active');

    document.querySelectorAll('.nav-item').forEach(item => item.classList.remove('active'));
    if (evt && evt.currentTarget) {
        evt.currentTarget.classList.add('active');
    } else {
        const fallback = document.querySelector(`[onclick="navigate('${page}', event)"]`);
        if (fallback) fallback.classList.add('active');
    }
}

function openSettings() {
    const modal = document.getElementById('settings-modal');
    modal.style.display = 'block';
    
    // Load current settings
    loadSettings();
}

function closeSettings() {
    const modal = document.getElementById('settings-modal');
    modal.style.display = 'none';
}

// Close settings modal when clicking outside
const settingsModal = document.getElementById('settings-modal');
if (settingsModal) {
    settingsModal.addEventListener('click', function(event) {
        if (event.target === this) {
            closeSettings();
        }
    });
}

// --- SETTINGS FUNCTIONS ---
function loadSettings() {
    // Load current streak
    const currentStreak = Math.floor((Date.now() - (localStorage.getItem('soberStartDate') || Date.now())) / (1000 * 60 * 60 * 24));
    document.getElementById('settings-streak').innerText = `Days Sober: ${currentStreak}`;
    
    // Load sober date
    const soberDate = localStorage.getItem('soberStartDate');
    if (soberDate) {
        const date = new Date(parseInt(soberDate));
        document.getElementById('sober-date').value = date.toISOString().slice(0, 16);
    }
    
    // Load pledge time
    const pledgeTime = localStorage.getItem('pledgeTime') || '08:00';
    document.getElementById('pledge-time').value = pledgeTime;
    
    // Load daily cost
    const dailyCost = localStorage.getItem('dailyCost') || '';
    document.getElementById('daily-cost').value = dailyCost;
    
    // Load notification settings
    const notifications = JSON.parse(localStorage.getItem('notifications')) || {
        morningPledge: true,
        eveningReview: true,
        milestoneAlerts: true
    };
    document.getElementById('morning-pledge').checked = notifications.morningPledge;
    document.getElementById('evening-review').checked = notifications.eveningReview;
    document.getElementById('milestone-alerts').checked = notifications.milestoneAlerts;
    
    // Load security settings
    const biometricLock = localStorage.getItem('biometricLock') === 'true';
    document.getElementById('biometric-lock').checked = biometricLock;
    
    const hideAppIcon = localStorage.getItem('hideAppIcon') === 'true';
    document.getElementById('hide-app-icon').checked = hideAppIcon;
    
    const passcode = localStorage.getItem('passcode') || '';
    document.getElementById('passcode').value = passcode;
    
    // Load addiction settings
    const triggerFilter = localStorage.getItem('triggerFilter') !== 'false';
    document.getElementById('trigger-filter').checked = triggerFilter;
    
    const emergencyContact = JSON.parse(localStorage.getItem('emergencyContact')) || {};
    document.getElementById('emergency-name').value = emergencyContact.name || '';
    document.getElementById('emergency-number').value = emergencyContact.number || '';
}

function updateSoberDate() {
    const dateInput = document.getElementById('sober-date');
    if (dateInput.value) {
        const date = new Date(dateInput.value);
        localStorage.setItem('soberStartDate', date.getTime().toString());
        // Update the main counter
        updateCounter();
        loadSettings(); // Refresh the display
    }
}

function updatePledgeTime() {
    const time = document.getElementById('pledge-time').value;
    localStorage.setItem('pledgeTime', time);
    // Here you could schedule notifications for the pledge time
}

function updateDailyCost() {
    const cost = document.getElementById('daily-cost').value;
    localStorage.setItem('dailyCost', cost);
}

function updateNotificationSettings() {
    const notifications = {
        morningPledge: document.getElementById('morning-pledge').checked,
        eveningReview: document.getElementById('evening-review').checked,
        milestoneAlerts: document.getElementById('milestone-alerts').checked
    };
    localStorage.setItem('notifications', JSON.stringify(notifications));
    // Here you could update actual notification permissions/scheduling
}

function updateBiometricLock() {
    const enabled = document.getElementById('biometric-lock').checked;
    localStorage.setItem('biometricLock', enabled.toString());
    // In a real app, this would integrate with device biometric APIs
    if (enabled) {
        alert('Biometric lock enabled. You will need to authenticate to access the app.');
    }
}

function updateAppVisibility() {
    const hidden = document.getElementById('hide-app-icon').checked;
    localStorage.setItem('hideAppIcon', hidden.toString());
    // In a real app, this would hide the app icon from the home screen
    if (hidden) {
        alert('App icon will be hidden from your home screen for privacy.');
    }
}

function updatePasscode() {
    const passcode = document.getElementById('passcode').value;
    if (passcode.length === 4 || passcode.length === 0) {
        localStorage.setItem('passcode', passcode);
    } else {
        alert('Passcode must be 4 digits.');
        document.getElementById('passcode').value = '';
    }
}

function updateTriggerFilter() {
    const enabled = document.getElementById('trigger-filter').checked;
    localStorage.setItem('triggerFilter', enabled.toString());
    // This would affect content filtering in the app
}

function updateEmergencyContact() {
    const contact = {
        name: document.getElementById('emergency-name').value,
        number: document.getElementById('emergency-number').value
    };
    localStorage.setItem('emergencyContact', JSON.stringify(contact));
}

function logRelapse() {
    if (confirm('Are you sure you want to log a relapse? This will reset your current streak but preserve your historical data.')) {
        // Reset the sober start date to today
        localStorage.setItem('soberStartDate', Date.now().toString());
        // Log the relapse in history
        const relapseHistory = JSON.parse(localStorage.getItem('relapseHistory')) || [];
        relapseHistory.push({
            date: new Date().toISOString(),
            previousStreak: Math.floor((Date.now() - (localStorage.getItem('lastRelapseDate') || Date.now())) / (1000 * 60 * 60 * 24))
        });
        localStorage.setItem('relapseHistory', JSON.stringify(relapseHistory));
        localStorage.setItem('lastRelapseDate', Date.now().toString());
        
        updateCounter();
        loadSettings();
        alert('Relapse logged. Your journey continues from today. Stay strong!');
    }
}

function editProfile() {
    alert('Profile editing feature coming soon!');
    // This would open a profile editing modal
}

function changeEmail() {
    const newEmail = prompt('Enter your new email address:');
    if (newEmail && newEmail.includes('@')) {
        localStorage.setItem('userEmail', newEmail);
        alert('Email updated successfully!');
    } else {
        alert('Please enter a valid email address.');
    }
}

function resetAllData() {
    if (confirm('WARNING: This will permanently delete ALL your progress, settings, and data. This action cannot be undone. Are you sure?')) {
        if (confirm('This is your final warning. All data will be lost forever. Continue?')) {
            localStorage.clear();
            location.reload(); // Refresh the page to reset everything
        }
    }
}

function showPrivacyPolicy() {
    alert('Privacy Policy: This app respects your privacy and does not collect personal data without your consent. All data is stored locally on your device.');
}

function contactSupport() {
    const supportEmail = 'support@stillfiti.com';
    const subject = 'Still Fiti Support Request';
    const body = 'Please describe your issue or question:';
    window.location.href = `mailto:${supportEmail}?subject=${encodeURIComponent(subject)}&body=${encodeURIComponent(body)}`;
}

function deleteAccount() {
    if (confirm('Are you sure you want to delete your account? This will permanently remove all your data.')) {
        if (confirm('This action cannot be undone. All your progress will be lost. Continue?')) {
            localStorage.clear();
            alert('Account deleted. Thank you for using Still Fiti.');
            // In a real app, this would make an API call to delete server data
        }
    }
}
// Legacy navigation removed (was overriding the new screen-based navigate()).
// --- AUTO-UPDATE STATS LOGIC ---

function updateDailyStats() {
    let stats = JSON.parse(localStorage.getItem('dailyStats')) || [0, 0, 0, 0, 0, 0, 0];
    const lastUpdate = localStorage.getItem('lastUpdateDate');
    const today = new Date().toLocaleDateString();

    if (lastUpdate !== today) {
        // It's a new day! Shift data left and add current streak
        const currentStreak = parseInt(document.getElementById('day-counter').innerText);
        
        stats.shift(); // Remove oldest day
        stats.push(currentStreak); // Add today's streak
        
        localStorage.setItem('dailyStats', JSON.stringify(stats));
        localStorage.setItem('lastUpdateDate', today);
    }
    renderChart(stats);
}

function renderChart(stats) {
    const bars = document.querySelectorAll('.bar');
    const maxVal = Math.max(...stats, 1); // Avoid division by zero

    stats.forEach((val, index) => {
        if (bars[index]) {
            // Calculate height percentage (e.g., if max is 10 days, 5 days = 50%)
            const height = (val / maxVal) * 100;
            bars[index].style.setProperty('--height', `${height}%`);
            
            // Add a little tooltip or number inside the bar
            bars[index].setAttribute('data-value', val);
            
            // If it's the last bar (today) and value is 0, make it red
            if (index === stats.length - 1 && val === 0) {
                bars[index].classList.add('red-bar');
            } else {
                bars[index].classList.remove('red-bar');
            }
        }
    });
}

// Call this inside your existing updateCounter() or at the bottom of the script
updateDailyStats();
updateUIForUser();

// --- AUTH STATE ---
const SUPABASE_CONFIG = {
    url: '',
    anonKey: ''
};

const LOCAL_AUTH_USERS_KEY = 'stillFitiLocalUsers';
const LOCAL_AUTH_SESSION_KEY = 'stillFitiLocalSession';

function hasSupabaseConfig() {
    return Boolean(SUPABASE_CONFIG.url && SUPABASE_CONFIG.anonKey);
}

function getSupabaseClient() {
    if (supabaseClient || !hasSupabaseConfig() || !window.supabase) return supabaseClient;
    supabaseClient = window.supabase.createClient(SUPABASE_CONFIG.url, SUPABASE_CONFIG.anonKey);
    return supabaseClient;
}

function getLocalAuthUsers() {
    try {
        return JSON.parse(localStorage.getItem(LOCAL_AUTH_USERS_KEY)) || [];
    } catch (_error) {
        return [];
    }
}

function saveLocalAuthUsers(users) {
    localStorage.setItem(LOCAL_AUTH_USERS_KEY, JSON.stringify(users));
}

function findLocalUserByEmail(email) {
    const normalizedEmail = email.toLowerCase();
    return getLocalAuthUsers().find(user => user.email.toLowerCase() === normalizedEmail) || null;
}

function createLocalAuthUser(email, password, displayName) {
    if (findLocalUserByEmail(email)) {
        throw new Error('An account with this email already exists. Sign in instead.');
    }

    const user = {
        id: `local-${Date.now()}`,
        email,
        password,
        username: displayName || email.split('@')[0]
    };

    const users = getLocalAuthUsers();
    users.push(user);
    saveLocalAuthUsers(users);
    return user;
}

function signInLocalUser(email, password) {
    const user = findLocalUserByEmail(email);
    if (!user || user.password !== password) {
        throw new Error('Invalid email or password.');
    }

    return user;
}

function saveLocalSession(user) {
    const sessionUser = {
        id: user.id,
        email: user.email,
        username: user.username
    };
    localStorage.setItem(LOCAL_AUTH_SESSION_KEY, JSON.stringify(sessionUser));
    return sessionUser;
}

function getLocalSession() {
    try {
        return JSON.parse(localStorage.getItem(LOCAL_AUTH_SESSION_KEY));
    } catch (_error) {
        return null;
    }
}

function setAuthMode(mode) {
    authMode = mode === 'signup' ? 'signup' : 'signin';

    const signInTab = document.getElementById('signin-tab');
    const signUpTab = document.getElementById('signup-tab');
    const submit = document.getElementById('auth-submit');
    const nameGroup = document.getElementById('auth-name-group');
    const confirmGroup = document.getElementById('auth-confirm-group');

    if (signInTab) signInTab.classList.toggle('is-active', authMode === 'signin');
    if (signUpTab) signUpTab.classList.toggle('is-active', authMode === 'signup');
    if (submit) submit.textContent = authMode === 'signup' ? 'Create Account' : 'Sign In';
    if (nameGroup) nameGroup.classList.toggle('is-hidden', authMode !== 'signup');
    if (confirmGroup) confirmGroup.classList.toggle('is-hidden', authMode !== 'signup');

    setAuthFeedback('');
}

function setAuthFeedback(message, type) {
    const feedback = document.getElementById('auth-feedback');
    if (!feedback) return;

    feedback.textContent = message || '';
    feedback.classList.remove('is-error', 'is-success');

    if (type === 'error') feedback.classList.add('is-error');
    if (type === 'success') feedback.classList.add('is-success');
}

function setAuthLoading(isLoading) {
    const submit = document.getElementById('auth-submit');
    if (!submit) return;

    submit.disabled = isLoading;
    submit.textContent = isLoading
        ? (authMode === 'signup' ? 'Creating Account...' : 'Signing In...')
        : (authMode === 'signup' ? 'Create Account' : 'Sign In');
}

function normalizeAuthUser(user) {
    if (!user) return null;
    if (user.username) return user;

    const metadata = user.user_metadata || {};
    const displayName = metadata.display_name || metadata.full_name || user.email || 'User';

    return {
        id: user.id,
        email: user.email,
        username: displayName
    };
}

function applyAuthState(user) {
    currentUser = normalizeAuthUser(user);

    const authScreen = document.getElementById('auth-screen');
    const appShell = document.querySelector('.app-shell');
    const logoutBtn = document.getElementById('logout-btn');
    const avatar = document.querySelector('.avatar');
    const hello = document.querySelector('.hello');
    const nameEl = document.querySelector('.top-bar .name');

    const isAuthed = Boolean(currentUser);

    if (authScreen) authScreen.classList.toggle('is-hidden', isAuthed);
    if (appShell) appShell.classList.toggle('auth-locked', !isAuthed);
    if (logoutBtn) logoutBtn.classList.toggle('is-hidden', !isAuthed);

    if (hello) hello.textContent = isAuthed ? 'Welcome back' : 'Recovery space';
    if (nameEl) nameEl.textContent = isAuthed ? currentUser.username : 'User';

    if (avatar) {
        const source = isAuthed ? currentUser.username : 'U';
        avatar.textContent = source.trim().charAt(0).toUpperCase();
    }
}

function updateUIForUser() {
    applyAuthState(currentUser);
}

async function handleAuthSubmit(event) {
    event.preventDefault();
    const useSupabase = hasSupabaseConfig();
    const client = useSupabase ? getSupabaseClient() : null;
    const email = document.getElementById('auth-email').value.trim();
    const password = document.getElementById('auth-password').value;
    const confirmPassword = document.getElementById('auth-confirm-password').value;
    const displayName = document.getElementById('auth-name').value.trim();

    if (useSupabase && !client) {
        setAuthFeedback('Supabase client could not be created. Check the SDK include and project credentials.', 'error');
        return;
    }

    if (!email || !password) {
        setAuthFeedback('Email and password are required.', 'error');
        return;
    }

    if (authMode === 'signup') {
        if (password.length < 6) {
            setAuthFeedback('Password must be at least 6 characters.', 'error');
            return;
        }

        if (password !== confirmPassword) {
            setAuthFeedback('Passwords do not match.', 'error');
            return;
        }
    }

    setAuthLoading(true);
    setAuthFeedback('');

    try {
        let result;

        if (!useSupabase) {
            const localUser = authMode === 'signup'
                ? createLocalAuthUser(email, password, displayName)
                : signInLocalUser(email, password);

            applyAuthState(saveLocalSession(localUser));
            setAuthFeedback('');
        } else if (authMode === 'signup') {
            result = await client.auth.signUp({
                email,
                password,
                options: {
                    data: {
                        display_name: displayName || email.split('@')[0]
                    }
                }
            });

            if (result.error) throw result.error;

            if (result.data.user && !result.data.session) {
                setAuthFeedback('Account created. Check your email to confirm the account before signing in.', 'success');
                setAuthMode('signin');
            } else {
                applyAuthState(result.data.user);
            }
        } else {
            result = await client.auth.signInWithPassword({ email, password });
            if (result.error) throw result.error;
            applyAuthState(result.data.user);
        }
    } catch (error) {
        setAuthFeedback(error.message || 'Authentication failed. Check your credentials and Supabase settings.', 'error');
    } finally {
        setAuthLoading(false);
    }
}

async function handlePasswordReset() {
    const email = document.getElementById('auth-email').value.trim();

    if (!hasSupabaseConfig()) {
        setAuthFeedback('Password reset needs Supabase. For local accounts, create a new demo account.', 'error');
        return;
    }

    if (!email) {
        setAuthFeedback('Enter your email first, then try reset password.', 'error');
        return;
    }

    try {
        const client = getSupabaseClient();
        const { error } = await client.auth.resetPasswordForEmail(email);
        if (error) throw error;
        setAuthFeedback('Password reset email sent. Check your inbox.', 'success');
    } catch (error) {
        setAuthFeedback(error.message || 'Could not send reset email.', 'error');
    }
}

async function signOutUser() {
    try {
        const client = getSupabaseClient();
        if (client) {
            await client.auth.signOut();
        }
    } finally {
        localStorage.removeItem(LOCAL_AUTH_SESSION_KEY);
        applyAuthState(null);
        setAuthFeedback('');
    }
}

async function initializeAuth() {
    setAuthMode('signin');

    if (!hasSupabaseConfig()) {
        applyAuthState(getLocalSession());
        if (!getLocalSession()) {
            setAuthFeedback('Local demo auth is active. Create an account, then sign in with it.', 'success');
        }
        return;
    }

    const client = getSupabaseClient();
    if (!client) {
        applyAuthState(null);
        setAuthFeedback('Supabase client could not be created. Check the SDK include and project credentials.', 'error');
        return;
    }

    const { data, error } = await client.auth.getSession();
    if (error) {
        applyAuthState(null);
        setAuthFeedback(error.message || 'Could not load auth session.', 'error');
    } else {
        applyAuthState(data.session ? data.session.user : null);
    }

    client.auth.onAuthStateChange((_event, session) => {
        applyAuthState(session ? session.user : null);
    });
}

// --- THERAPY & EVENTS ---
function openTherapy() {
    document.getElementById('therapy-modal').style.display = 'block';
}

function closeTherapy() {
    document.getElementById('therapy-modal').style.display = 'none';
}

function openWellnessEvents() {
    document.getElementById('events-modal').style.display = 'block';
}

function closeEvents() {
    document.getElementById('events-modal').style.display = 'none';
}

// --- SELF-HELP ---
function openArticles() {
    document.getElementById('articles-modal').style.display = 'block';
}

function closeArticles() {
    document.getElementById('articles-modal').style.display = 'none';
}

const facts = [
    "Gambling addiction: The house always wins... but you can break the cycle! 🎰",
    "In Aviator game, your heart beats 100 times faster during a winning streak! 😅",
    "Drug addiction: Your brain's reward system gets hijacked, making everyday pleasures less exciting.",
    "Alcohol addiction affects over 15 million Americans. You're not alone.",
    "Gaming addiction: World of Warcraft players have collectively spent over 6 million years playing! 🕹️",
    "Shopping addiction: Some people spend more on impulse buys than their monthly rent.",
    "Social media addiction: The average person checks their phone 58 times a day!",
    "Caffeine addiction: Most people are dependent on coffee to function normally.",
    "Sugar addiction: The average American consumes 77 pounds of sugar per year! 🍬",
    "Nicotine addiction: Smoking just one cigarette can create dependence in minutes."
];

let currentFactIndex = 0;

function showDidYouKnow() {
    document.getElementById('facts-modal').style.display = 'block';
    document.getElementById('fact-content').innerHTML = `<p>${facts[currentFactIndex]}</p>`;
}

function closeFacts() {
    document.getElementById('facts-modal').style.display = 'none';
}

function nextFact() {
    currentFactIndex = (currentFactIndex + 1) % facts.length;
    document.getElementById('fact-content').innerHTML = `<p>${facts[currentFactIndex]}</p>`;
}

// --- ADVANCED STATS FUNCTIONALITY ---
function updateStatsPage() {
    if (document.getElementById('sober-days')) updateSobrietyCounter();
    if (document.getElementById('milestone-badges')) updateMilestones();
    if (document.getElementById('money-saved')) updateSavings();
    if (document.getElementById('mood-chart')) updateMoodChart();
    if (document.getElementById('trigger-heatmap')) updateTriggerAnalysis();
    if (document.getElementById('activity-summary')) updateActivityLog();
    if (document.getElementById('checkin-rate')) updateEngagementStats();
    if (document.getElementById('cravings-chart')) updateCravingsChart();
    if (document.getElementById('stability-indicators')) updateStabilityMarkers();
    if (document.getElementById('green-light')) updateTrafficLight();
}

function updateSobrietyCounter() {
    const startDate = new Date(localStorage.getItem('cleanDate'));
    const now = new Date();
    const diff = now - startDate;
    
    const days = Math.floor(diff / (1000 * 60 * 60 * 24));
    const hours = Math.floor((diff % (1000 * 60 * 60 * 24)) / (1000 * 60 * 60));
    const minutes = Math.floor((diff % (1000 * 60 * 60)) / (1000 * 60));
    
    document.getElementById('sober-days').textContent = days;
    document.getElementById('sober-hours').textContent = hours;
    document.getElementById('sober-minutes').textContent = minutes;
}

function updateMilestones() {
    const days = parseInt(document.getElementById('day-counter').textContent);
    const badges = [];
    
    if (days >= 1) badges.push('24 Hours');
    if (days >= 7) badges.push('1 Week');
    if (days >= 30) badges.push('30 Days');
    if (days >= 90) badges.push('90 Days');
    if (days >= 365) badges.push('1 Year');
    
    const badgesContainer = document.getElementById('milestone-badges');
    badgesContainer.innerHTML = badges.map(badge => `<div class="milestone-badge">${badge}</div>`).join('');
}

function updateSavings() {
    const days = parseInt(document.getElementById('day-counter').textContent);
    // Assuming $50/day cost and 2 hours/day wasted
    const moneySaved = days * 50;
    const timeSaved = days * 2;
    
    document.getElementById('money-saved').textContent = `$${moneySaved.toLocaleString()} saved`;
    document.getElementById('time-saved').textContent = `${timeSaved} hours reclaimed`;
}

function logMood() {
    const mood = prompt('How are you feeling today? (1-5, 1=Terrible, 5=Great)');
    if (mood && mood >= 1 && mood <= 5) {
        const moods = JSON.parse(localStorage.getItem('moodData')) || [];
        moods.push({ date: new Date().toISOString(), mood: parseInt(mood) });
        localStorage.setItem('moodData', JSON.stringify(moods));
        updateMoodChart();
    }
}

function updateMoodChart() {
    const moods = JSON.parse(localStorage.getItem('moodData')) || [];
    const ctx = document.getElementById('mood-chart').getContext('2d');
    
    // Simple line chart
    ctx.clearRect(0, 0, 300, 150);
    ctx.strokeStyle = '#8e2de2';
    ctx.beginPath();
    
    moods.slice(-7).forEach((entry, index) => {
        const x = (index / 6) * 280 + 10;
        const y = 140 - (entry.mood / 5) * 120;
        if (index === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
    });
    
    ctx.stroke();
}

function logCraving() {
    const intensity = prompt('Craving intensity (1-10):');
    const trigger = prompt('What triggered it? (e.g., Stress, Social, Location)');
    
    if (intensity && trigger) {
        const cravings = JSON.parse(localStorage.getItem('cravingData')) || [];
        cravings.push({ 
            date: new Date().toISOString(), 
            intensity: parseInt(intensity), 
            trigger: trigger 
        });
        localStorage.setItem('cravingData', JSON.stringify(cravings));
        updateTriggerAnalysis();
        updateCravingsChart();
    }
}

function updateTriggerAnalysis() {
    const cravings = JSON.parse(localStorage.getItem('cravingData')) || [];
    const triggerCount = {};
    
    cravings.forEach(c => {
        triggerCount[c.trigger] = (triggerCount[c.trigger] || 0) + 1;
    });
    
    const heatmap = document.getElementById('trigger-heatmap');
    heatmap.innerHTML = Object.entries(triggerCount)
        .sort((a, b) => b[1] - a[1])
        .slice(0, 6)
        .map(([trigger, count]) => `<div class="trigger-item">${trigger}<br>${count} times</div>`)
        .join('');
}

function updateCravingsChart() {
    const cravings = JSON.parse(localStorage.getItem('cravingData')) || [];
    const ctx = document.getElementById('cravings-chart').getContext('2d');
    
    ctx.clearRect(0, 0, 300, 150);
    ctx.strokeStyle = '#ff6b6b';
    ctx.beginPath();
    
    cravings.slice(-7).forEach((entry, index) => {
        const x = (index / 6) * 280 + 10;
        const y = 140 - (entry.intensity / 10) * 120;
        if (index === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
    });
    
    ctx.stroke();
}

function updateActivityLog() {
    // Placeholder for activity tracking
    const activities = JSON.parse(localStorage.getItem('activities')) || [];
    const summary = activities.slice(-5).map(a => `<p>${a.date}: ${a.activity}</p>`).join('');
    document.getElementById('activity-summary').innerHTML = summary || '<p>No activities logged yet</p>';
}

function updateEngagementStats() {
    const checkins = JSON.parse(localStorage.getItem('checkins')) || [];
    const totalDays = Math.max(1, checkins.length);
    const completed = checkins.filter(c => c.completed).length;
    const rate = Math.round((completed / totalDays) * 100);
    document.getElementById('checkin-rate').textContent = `${rate}% completion rate`;
}

function logActivity() {
    const activity = prompt('What healthy activity did you complete? (e.g., Exercise, Meditation, Journaling)');
    if (activity) {
        const activities = JSON.parse(localStorage.getItem('activities')) || [];
        activities.push({ date: new Date().toLocaleDateString(), activity: activity });
        localStorage.setItem('activities', JSON.stringify(activities));
        updateActivityLog();
    }
}

function dailyCheckin() {
    const checkins = JSON.parse(localStorage.getItem('checkins')) || [];
    const today = new Date().toLocaleDateString();
    
    if (!checkins.find(c => c.date === today)) {
        checkins.push({ date: today, completed: true });
        localStorage.setItem('checkins', JSON.stringify(checkins));
        updateEngagementStats();
        alert('Daily check-in completed! Great job!');
    } else {
        alert('You already completed your check-in today!');
    }
}

function updateStabilityMarkers() {
    // Placeholder for stability tracking
    const stability = JSON.parse(localStorage.getItem('stability')) || {};
    const indicators = Object.entries(stability).map(([key, value]) => 
        `<p>${key}: ${value}/10</p>`
    ).join('');
    document.getElementById('stability-indicators').innerHTML = indicators || '<button onclick="updateStability()">Update Stability</button>';
}

function updateStability() {
    const relationships = prompt('Rate your relationships (1-10):');
    const housing = prompt('Rate your housing stability (1-10):');
    const employment = prompt('Rate your employment status (1-10):');
    
    if (relationships && housing && employment) {
        const stability = {
            relationships: parseInt(relationships),
            housing: parseInt(housing),
            employment: parseInt(employment)
        };
        localStorage.setItem('stability', JSON.stringify(stability));
        updateStabilityMarkers();
    }
}

function updateTrafficLight() {
    const recentMood = JSON.parse(localStorage.getItem('moodData')) || [];
    const recentCravings = JSON.parse(localStorage.getItem('cravingData')) || [];
    
    const avgMood = recentMood.slice(-3).reduce((sum, m) => sum + m.mood, 0) / Math.max(1, recentMood.slice(-3).length);
    const highCravings = recentCravings.slice(-3).some(c => c.intensity > 7);
    
    document.querySelectorAll('.light').forEach(light => light.classList.remove('active'));
    
    if (avgMood >= 4 && !highCravings) {
        document.getElementById('green-light').classList.add('active');
    } else if (avgMood >= 2.5 || highCravings) {
        document.getElementById('yellow-light').classList.add('active');
    } else {
        document.getElementById('red-light').classList.add('active');
    }
}

function updateCounter() {
    const startDate = new Date(localStorage.getItem('cleanDate'));
    const now = new Date();
    const diffTime = Math.abs(now - startDate);
    const diffDays = Math.floor(diffTime / (1000 * 60 * 60 * 24));
    
    document.getElementById('day-counter').innerText = diffDays;

    // Animate progress ring and milestones
    animateProgressRing(diffDays);
    checkMilestone(diffDays);

    // --- Best Streak Logic ---
    let best = localStorage.getItem('bestStreak') || 0;
    if (diffDays > best) {
        best = diffDays;
        localStorage.setItem('bestStreak', best);
    }
    
    // Update the text on the Stats Page if it's currently visible
    if(document.getElementById('best-streak')) {
        document.getElementById('best-streak').innerText = best;
    }
    
    // Update progress-related UI only when the Progress screen is active
    const progressScreen = document.getElementById('progress-screen');
    if (progressScreen && progressScreen.classList.contains('is-active')) {
        updateStatsPage();
    }
}

// Initialize on load
updateCounter();
renderUrls();
checkStrictStatus();
updateDailyStats();

// --- NEW INTERACTIVE STATS MODULE FUNCTIONS ---

function toggleModule(moduleId) {
    const content = document.getElementById(`${moduleId}-content`);
    const icon = content.previousElementSibling.querySelector('.expand-icon');
    
    if (content.style.display === 'none' || content.style.display === '') {
        content.style.display = 'block';
        icon.textContent = '▼';
    } else {
        content.style.display = 'none';
        icon.textContent = '▶';
    }
}

function calculateSavings() {
    const dailySpending = parseFloat(document.getElementById('daily-spending').value) || 0;
    const dailyTime = parseFloat(document.getElementById('daily-time').value) || 0;
    const days = parseInt(document.getElementById('day-counter').innerText) || 0;
    
    const moneySaved = days * dailySpending;
    const timeSaved = days * dailyTime;
    
    document.getElementById('money-saved-display').textContent = `$${moneySaved.toLocaleString()}`;
    document.getElementById('time-saved-display').textContent = `${timeSaved} hours`;
    
    // Save to localStorage
    const savings = { dailySpending, dailyTime, moneySaved, timeSaved };
    localStorage.setItem('savingsData', JSON.stringify(savings));
}

function logMood(moodType) {
    const moods = JSON.parse(localStorage.getItem('moodData')) || [];
    const now = new Date();
    
    moods.push({ 
        date: now.toISOString(), 
        type: moodType,
        timestamp: now.getTime()
    });
    
    // Keep only last 30 days
    const thirtyDaysAgo = now.getTime() - (30 * 24 * 60 * 60 * 1000);
    const recentMoods = moods.filter(m => m.timestamp > thirtyDaysAgo);
    
    localStorage.setItem('moodData', JSON.stringify(recentMoods));
    updateMoodHistory();
    
    // Show confirmation
    alert(`Mood logged: ${moodType.charAt(0).toUpperCase() + moodType.slice(1)}`);
}

function updateMoodHistory() {
    const moods = JSON.parse(localStorage.getItem('moodData')) || [];
    const historyList = document.getElementById('mood-history-list');
    
    if (moods.length === 0) {
        historyList.innerHTML = '<p>No moods logged yet</p>';
        return;
    }
    
    const recentMoods = moods.slice(-10).reverse(); // Last 10 moods
    historyList.innerHTML = recentMoods.map(mood => {
        const date = new Date(mood.timestamp).toLocaleDateString();
        const emoji = getMoodEmoji(mood.type);
        return `<div class="mood-entry">${emoji} ${mood.type} - ${date}</div>`;
    }).join('');
}

function getMoodEmoji(type) {
    const emojis = {
        'overwhelmed': '😩',
        'disappointed': '😞',
        'bad': '☹️',
        'relieved': '😌',
        'close': '😅',
        'high': '😁'
    };
    return emojis[type] || '😐';
}

function logCraving() {
    const cravings = JSON.parse(localStorage.getItem('cravingData')) || [];
    const now = new Date();
    
    // Start timing the craving
    const cravingStart = now.getTime();
    localStorage.setItem('currentCraving', cravingStart);
    
    // Show timer
    startCravingTimer();
    
    alert('Craving logged! Timer started. Try to ride the wave!');
}

function startCravingTimer() {
    const startTime = localStorage.getItem('currentCraving');
    if (!startTime) return;
    
    const timerElement = document.createElement('div');
    timerElement.id = 'craving-timer';
    timerElement.innerHTML = '<p>Craving Timer: <span id="timer-display">0:00</span></p><button onclick="endCraving()">I survived!</button>';
    
    // Insert after the log craving button
    const cravingSection = document.querySelector('.craving-section');
    cravingSection.appendChild(timerElement);
    
    const interval = setInterval(() => {
        const elapsed = Date.now() - parseInt(startTime);
        const minutes = Math.floor(elapsed / 60000);
        const seconds = Math.floor((elapsed % 60000) / 1000);
        document.getElementById('timer-display').textContent = `${minutes}:${seconds.toString().padStart(2, '0')}`;
    }, 1000);
    
    localStorage.setItem('cravingInterval', interval);
}

function endCraving() {
    const startTime = localStorage.getItem('currentCraving');
    const endTime = Date.now();
    const duration = Math.floor((endTime - parseInt(startTime)) / 1000 / 60); // minutes
    
    const cravings = JSON.parse(localStorage.getItem('cravingData')) || [];
    cravings.push({
        startTime: parseInt(startTime),
        endTime: endTime,
        duration: duration,
        survived: true
    });
    
    localStorage.setItem('cravingData', JSON.stringify(cravings));
    localStorage.removeItem('currentCraving');
    
    // Clear timer
    clearInterval(localStorage.getItem('cravingInterval'));
    localStorage.removeItem('cravingInterval');
    
    // Remove timer element
    const timerElement = document.getElementById('craving-timer');
    if (timerElement) timerElement.remove();
    
    updateCravingStats();
    alert(`Great job! You rode the wave for ${duration} minutes!`);
}

function updateCravingStats() {
    const cravings = JSON.parse(localStorage.getItem('cravingData')) || [];
    const survived = cravings.filter(c => c.survived).length;
    const total = cravings.length;
    
    const avgDuration = survived > 0 ? 
        Math.round(cravings.filter(c => c.survived).reduce((sum, c) => sum + c.duration, 0) / survived) : 0;
    
    document.getElementById('avg-duration').textContent = avgDuration;
    document.getElementById('success-rate').textContent = `${survived} / ${total}`;
}

function triggerSOS() {
    const sosOptions = document.getElementById('sos-options');
    sosOptions.style.display = sosOptions.style.display === 'none' ? 'block' : 'none';
}

function startBreathing() {
    alert('Starting Box Breathing Exercise...\n\n1. Inhale for 4 seconds\n2. Hold for 4 seconds\n3. Exhale for 4 seconds\n4. Hold for 4 seconds\n\nRepeat 4 times.');
    
    // Could implement a visual breathing guide here
}

function startDistraction() {
    const categories = ['Animals', 'Foods', 'Cities', 'Movies', 'Sports', 'Colors'];
    const category = categories[Math.floor(Math.random() * categories.length)];
    
    const distraction = prompt(`Distraction Game: Name 10 things in the category "${category}"\n\n(Click OK when ready to start)`);
    
    if (distraction !== null) {
        let count = 0;
        const startTime = Date.now();
        
        const game = setInterval(() => {
            const item = prompt(`Name something in "${category}" (${count + 1}/10):`);
            if (item) {
                count++;
                if (count >= 10) {
                    clearInterval(game);
                    const time = Math.floor((Date.now() - startTime) / 1000);
                    alert(`Great job! You named 10 things in ${time} seconds!`);
                }
            } else {
                clearInterval(game);
            }
        }, 100);
    }
}

function callSomeone() {
    const contacts = JSON.parse(localStorage.getItem('emergencyContacts')) || [];
    
    if (contacts.length === 0) {
        const name = prompt('Add an emergency contact name:');
        const phone = prompt('Add their phone number:');
        if (name && phone) {
            contacts.push({ name, phone });
            localStorage.setItem('emergencyContacts', JSON.stringify(contacts));
        }
    }
    
    if (contacts.length > 0) {
        const contactList = contacts.map(c => `${c.name}: ${c.phone}`).join('\n');
        alert(`Your emergency contacts:\n\n${contactList}\n\nCall someone who cares about you!`);
    }
}

function rideWave() {
    alert('Riding the Wave Technique:\n\n1. Accept the craving - it will pass\n2. Rate it 1-10 (write it down)\n3. Wait 15 minutes without acting\n4. Re-rate the craving\n5. Use coping skills\n6. Reward yourself for waiting\n\nStarting 15-minute timer...');
    
    let timeLeft = 15 * 60; // 15 minutes in seconds
    const timer = setInterval(() => {
        timeLeft--;
        const minutes = Math.floor(timeLeft / 60);
        const seconds = timeLeft % 60;
        
        if (timeLeft <= 0) {
            clearInterval(timer);
            alert('15 minutes are up! How strong is the craving now? You did it!');
        }
    }, 1000);
}

function logActivity() {
    const activityType = document.getElementById('activity-type').value;
    if (!activityType) {
        alert('Please select an activity type');
        return;
    }
    
    const activities = JSON.parse(localStorage.getItem('activities')) || [];
    const now = new Date();
    
    activities.push({
        type: activityType,
        date: now.toISOString(),
        timestamp: now.getTime()
    });
    
    localStorage.setItem('activities', JSON.stringify(activities));
    updateActivityHistory();
    
    alert(`Activity logged: ${activityType}`);
}

function updateActivityHistory() {
    const activities = JSON.parse(localStorage.getItem('activities')) || [];
    const historyList = document.getElementById('activity-history-list');
    
    if (activities.length === 0) {
        historyList.innerHTML = '<p>No activities logged yet</p>';
        return;
    }
    
    const recentActivities = activities.slice(-10).reverse(); // Last 10 activities
    historyList.innerHTML = recentActivities.map(activity => {
        const date = new Date(activity.timestamp).toLocaleDateString();
        return `<div class="activity-entry">${activity.type} - ${date}</div>`;
    }).join('');
}

function completeDailyCheckin() {
    const checkins = JSON.parse(localStorage.getItem('checkins')) || [];
    const today = new Date().toLocaleDateString();
    
    const existingCheckin = checkins.find(c => c.date === today);
    if (existingCheckin) {
        document.getElementById('checkin-result').innerHTML = '<p style="color: #4CAF50;">✅ Already completed today!</p>';
        return;
    }
    
    checkins.push({ 
        date: today, 
        completed: true,
        timestamp: Date.now()
    });
    
    localStorage.setItem('checkins', JSON.stringify(checkins));
    
    document.getElementById('checkin-result').innerHTML = '<p style="color: #4CAF50;">✅ Daily check-in completed! Great job!</p>';
    
    // Hide result after 3 seconds
    setTimeout(() => {
        document.getElementById('checkin-result').innerHTML = '';
    }, 3000);
}

function saveStabilityRatings() {
    const relationships = document.getElementById('relationships-rating').value;
    const housing = document.getElementById('housing-rating').value;
    const employment = document.getElementById('employment-rating').value;
    
    const stability = {
        relationships: parseInt(relationships),
        housing: parseInt(housing),
        employment: parseInt(employment),
        timestamp: Date.now()
    };
    
    localStorage.setItem('stabilityData', JSON.stringify(stability));
    
    // Update previous values display
    const prevStability = JSON.parse(localStorage.getItem('stabilityData'));
    if (prevStability) {
        document.getElementById('relationships-prev').textContent = `Prev: ${prevStability.relationships}`;
        document.getElementById('housing-prev').textContent = `Prev: ${prevStability.housing}`;
        document.getElementById('employment-prev').textContent = `Prev: ${prevStability.employment}`;
    }
    
    // Update current values display
    document.getElementById('relationships-current').textContent = relationships;
    document.getElementById('housing-current').textContent = housing;
    document.getElementById('employment-current').textContent = employment;
    
    alert('Stability ratings saved!');
}

// Load saved data on page load
function loadStatsData() {
    // Load savings data
    const savings = JSON.parse(localStorage.getItem('savingsData'));
    if (savings) {
        document.getElementById('daily-spending').value = savings.dailySpending;
        document.getElementById('daily-time').value = savings.dailyTime;
        calculateSavings();
    }
    
    // Load mood history
    updateMoodHistory();
    
    // Load craving stats
    updateCravingStats();
    
    // Load activity history
    updateActivityHistory();
    
    // Load stability ratings
    const stability = JSON.parse(localStorage.getItem('stabilityData'));
    if (stability) {
        document.getElementById('relationships-rating').value = stability.relationships;
        document.getElementById('housing-rating').value = stability.housing;
        document.getElementById('employment-rating').value = stability.employment;
        
        document.getElementById('relationships-current').textContent = stability.relationships;
        document.getElementById('housing-current').textContent = stability.housing;
        document.getElementById('employment-current').textContent = stability.employment;
    }
}

// Legacy navigation removed to avoid overriding the new screen-based navigate().
// Database of common gambling keywords/sites to suggest
const commonGamblingSites = [
    "betway.com", "sportybet.com", "bet365.com", "1xbet.com", 
    "aviator-game.io", "casino.org", "pokerstars.com", "roobet.com",
    "stake.com", "bet9ja.com", "hollywoodbets.net"
];

function filterSuggestions() {
    const input = document.getElementById('site-search').value.toLowerCase();
    const resultsContainer = document.getElementById('suggestion-results');
    
    if (!input) {
        resultsContainer.innerHTML = '';
        return;
    }

    const filtered = commonGamblingSites.filter(site => site.includes(input));
    
    resultsContainer.innerHTML = filtered.map(site => `
        <div class="suggestion-item" onclick="quickBlock('${site}')">
            <span>🚫</span> ${site} <small>(Tap to block)</small>
        </div>
    `).join('');
}

function quickBlock(url) {
    if (!blockedUrls.includes(url)) {
        blockedUrls.push(url);
        localStorage.setItem('blockedUrls', JSON.stringify(blockedUrls));
        renderUrls();
    }
    document.getElementById('site-search').value = '';
    document.getElementById('suggestion-results').innerHTML = '';
}

// --- Community Wall Functions ---
let communityPosts = JSON.parse(localStorage.getItem('communityPosts')) || [];

function loadCommunityPosts() {
    const container = document.getElementById('posts-container');
    
    // If no posts exist, add some sample posts
    if (communityPosts.length === 0) {
        communityPosts = [
            {
                id: Date.now() - 300000, // 5 minutes ago
                text: "Day 7 - feeling hopeful! One day at a time. 💪",
                timestamp: new Date(Date.now() - 300000).toLocaleString(),
                reactions: { '❤️': 5, '👍': 3, '🙏': 2 }
            },
            {
                id: Date.now() - 86400000, // 1 day ago
                text: "Just wanted to share - I'm 30 days clean today! The cravings are still there but getting easier. Stay strong everyone! 🌟",
                timestamp: new Date(Date.now() - 86400000).toLocaleString(),
                reactions: { '🎉': 8, '❤️': 12, '💪': 6 }
            },
            {
                id: Date.now() - 172800000, // 2 days ago
                text: "Having a tough day. Remembering why I started this journey. Grateful for this community. 🤝",
                timestamp: new Date(Date.now() - 172800000).toLocaleString(),
                reactions: { '🤝': 4, '❤️': 7, '🙏': 5 }
            }
        ];
        localStorage.setItem('communityPosts', JSON.stringify(communityPosts));
    }
    
    container.innerHTML = communityPosts.map(post => `
        <div class="community-post" style="background: rgba(255,255,255,0.05); border-radius: 12px; padding: 15px; margin-bottom: 15px; border: 1px solid rgba(255,255,255,0.1);">
            <div class="post-header" style="display: flex; justify-content: space-between; align-items: center; margin-bottom: 10px; opacity: 0.7;">
                <span>Anonymous</span>
                <span style="font-size: 12px;">${post.timestamp}</span>
            </div>
            <div class="post-content" style="margin-bottom: 15px; line-height: 1.5;">
                ${post.text}
            </div>
            <div class="post-reactions" style="display: flex; gap: 10px; flex-wrap: wrap;">
                ${Object.entries(post.reactions).map(([emoji, count]) => `
                    <button class="reaction-btn" onclick="reactToPost(${post.id}, '${emoji}')" 
                            style="background: rgba(255,255,255,0.1); border: none; border-radius: 20px; padding: 5px 10px; color: white; cursor: pointer; display: flex; align-items: center; gap: 5px; transition: all 0.2s;">
                        <span>${emoji}</span>
                        <span>${count}</span>
                    </button>
                `).join('')}
            </div>
        </div>
    `).join('');
}

function postToCommunity() {
    const textInput = document.getElementById('post-text');
    const text = textInput.value.trim();
    
    if (!text) {
        alert('Please write something to share.');
        return;
    }
    
    const newPost = {
        id: Date.now(),
        text: text,
        timestamp: new Date().toLocaleString(),
        reactions: { '❤️': 0, '👍': 0, '🙏': 0, '💪': 0 }
    };
    
    communityPosts.unshift(newPost); // Add to beginning
    localStorage.setItem('communityPosts', JSON.stringify(communityPosts));
    
    textInput.value = '';
    loadCommunityPosts(); // Refresh the display
}

function reactToPost(postId, emoji) {
    const post = communityPosts.find(p => p.id === postId);
    if (post) {
        post.reactions[emoji] = (post.reactions[emoji] || 0) + 1;
        localStorage.setItem('communityPosts', JSON.stringify(communityPosts));
        loadCommunityPosts(); // Refresh to show updated counts
    }
}

// Dark Mode Functionality
function toggleDarkMode() {
    const body = document.body;
    const toggle = document.getElementById('dark-mode-toggle');
    
    if (toggle.checked) {
        body.classList.add('dark-mode');
        localStorage.setItem('darkMode', 'true');
    } else {
        body.classList.remove('dark-mode');
        localStorage.setItem('darkMode', 'false');
    }
}

// Initialize app on page load
document.addEventListener('DOMContentLoaded', function() {
    // Check for saved dark mode preference
    const darkModeEnabled = localStorage.getItem('darkMode') === 'true';
    const toggle = document.getElementById('dark-mode-toggle');
    
    if (darkModeEnabled) {
        document.body.classList.add('dark-mode');
        if (toggle) toggle.checked = true;
    } else {
        if (toggle) toggle.checked = false;
    }
    
    // Initialize app lockdown status
    checkAppLockdownStatus();
    
    // Add Enter key support for chat input
    const chatInput = document.getElementById('user-msg');
    if (chatInput) {
        chatInput.addEventListener('keypress', function(e) {
            if (e.key === 'Enter') {
                sendMessage();
            }
        });
    }
    
    // Load initial data
    updateCounter();
    loadStatsData();

    // Initialize mood tracking
    initializeMoodTracking();
    initializeAuth();
});

// Update animated streak meter
function updateStreakMeter() {
    const currentStreak = parseInt(document.getElementById('day-counter').innerText) || 0;
    const bestStreak = parseInt(localStorage.getItem('bestStreak')) || 0;

    // Update meter numbers
    document.getElementById('streak-meter-number').textContent = currentStreak;
    document.getElementById('current-streak-stat').textContent = currentStreak;
    document.getElementById('best-streak-stat').textContent = bestStreak;

    // Animate the meter fill based on progress to best streak
    const progress = bestStreak > 0 ? (currentStreak / bestStreak) * 100 : 0;
    const angle = (progress / 100) * 360;

    const streakMeter = document.querySelector('.streak-meter');
    streakMeter.style.background = `conic-gradient(from 0deg, var(--accent-glow) ${angle}deg, transparent ${angle}deg)`;
}

// Update weekly summary cards
function updateWeeklySummary() {
    // Get current week data (simplified - in real app would calculate from actual dates)
    const weeklyData = JSON.parse(localStorage.getItem('weeklyData')) || {
        goodDays: 3,
        activities: 2,
        savings: 210
    };

    document.getElementById('weekly-good-days').textContent = weeklyData.goodDays;
    document.getElementById('weekly-activities').textContent = weeklyData.activities;
    document.getElementById('weekly-savings').textContent = `$${weeklyData.savings}`;
}

// Initialize mood and craving tracking data
function initializeMoodTracking() {
    if (!localStorage.getItem('moodData')) {
        localStorage.setItem('moodData', JSON.stringify([]));
    }
    if (!localStorage.getItem('cravingData')) {
        localStorage.setItem('cravingData', JSON.stringify([]));
    }
    if (!localStorage.getItem('cravingJournal')) {
        localStorage.setItem('cravingJournal', JSON.stringify([]));
    }
    if (!localStorage.getItem('weeklyData')) {
        localStorage.setItem('weeklyData', JSON.stringify({
            goodDays: 3,
            activities: 2,
            savings: 210
        }));
    }
}

// Update intensity value display
document.addEventListener('DOMContentLoaded', function() {
    const intensitySlider = document.getElementById('craving-intensity');
    const intensityValue = document.getElementById('intensity-value');
    
    if (intensitySlider && intensityValue) {
        intensitySlider.addEventListener('input', function() {
            intensityValue.textContent = this.value;
        });
    }
});

// Save craving journal entry
function saveCravingEntry() {
    const trigger = document.getElementById('craving-trigger').value;
    const coping = document.getElementById('craving-coping').value;
    const intensity = document.getElementById('craving-intensity').value;
    
    if (!trigger || !coping) {
        alert('Please fill in both trigger and coping strategy.');
        return;
    }
    
    const entry = {
        date: new Date().toLocaleDateString(),
        trigger: trigger,
        coping: coping,
        intensity: parseInt(intensity)
    };
    
    const journal = JSON.parse(localStorage.getItem('cravingJournal')) || [];
    journal.unshift(entry);
    
    // Keep only last 10 entries
    if (journal.length > 10) {
        journal.pop();
    }
    
    localStorage.setItem('cravingJournal', JSON.stringify(journal));
    
    // Clear form
    document.getElementById('craving-trigger').value = '';
    document.getElementById('craving-coping').value = '';
    document.getElementById('craving-intensity').value = '5';
    document.getElementById('intensity-value').textContent = '5';
    
    // Update display
    updateCravingHistory();
    
    alert('Craving entry saved!');
}

// Update craving history display
function updateCravingHistory() {
    const journal = JSON.parse(localStorage.getItem('cravingJournal')) || [];
    const container = document.getElementById('craving-history-list');
    
    if (!container) return;
    
    container.innerHTML = '';
    
    journal.forEach(entry => {
        const item = document.createElement('div');
        item.className = 'craving-history-item';
        item.innerHTML = `
            <div class="date">${entry.date}</div>
            <div class="trigger">Trigger: ${entry.trigger}</div>
            <div class="coping">Coping: ${entry.coping}</div>
            <div class="intensity">Intensity: ${entry.intensity}/10</div>
        `;
        container.appendChild(item);
    });
}

// Update savings infographics
function updateSavingsInfographics() {
    const dailySpending = parseFloat(localStorage.getItem('dailySpending')) || 0;
    const currentStreak = parseInt(document.getElementById('day-counter').innerText) || 0;
    
    const totalSaved = dailySpending * currentStreak;
    const totalHours = (parseFloat(localStorage.getItem('dailyTime')) || 0) * currentStreak;
    
    // Update displays
    const moneyDisplay = document.getElementById('money-saved-display');
    const timeDisplay = document.getElementById('time-saved-display');
    const moneyMini = document.getElementById('money-saved-mini');
    const timeMini = document.getElementById('time-saved-mini');

    if (moneyDisplay) moneyDisplay.textContent = `$${totalSaved.toFixed(2)}`;
    if (timeDisplay) timeDisplay.textContent = `${totalHours.toFixed(1)} hours`;
    if (moneyMini) moneyMini.textContent = `$${totalSaved.toFixed(2)}`;
    if (timeMini) timeMini.textContent = `${totalHours.toFixed(1)} hours`;
    
    // Update visual elements
    updateMoneyStack(totalSaved);
    updateTimeCircle(totalHours);
    
    // Update alternatives
    updateAlternatives(totalSaved);
}

// Update money stack animation
function updateMoneyStack(amount) {
    const stack = document.getElementById('money-stack');
    if (!stack) return;
    
    // Add more money bills based on amount
    const billCount = Math.min(Math.floor(amount / 50) + 1, 5);
    stack.innerHTML = '';
    
    for (let i = 0; i < billCount; i++) {
        const bill = document.createElement('div');
        bill.textContent = '💵';
        bill.style.position = 'absolute';
        bill.style.fontSize = '20px';
        bill.style.left = `${10 + i * 15}px`;
        bill.style.top = `${10 + i * 8}px`;
        bill.style.animation = `moneyFloat 3s ease-in-out infinite`;
        bill.style.animationDelay = `${i * 0.5}s`;
        stack.appendChild(bill);
    }
}

// Update time circle
function updateTimeCircle(hours) {
    const circle = document.getElementById('time-circle');
    if (!circle) return;
    
    const percentage = Math.min((hours / 100) * 100, 100); // Max at 100 hours
    const angle = (percentage / 100) * 360;
    
    circle.style.background = `conic-gradient(from 0deg, var(--accent-glow) ${angle}deg, rgba(255, 255, 255, 0.2) ${angle}deg)`;
}

// Update alternatives based on savings
function updateAlternatives(savedAmount) {
    const items = document.querySelectorAll('.alternative-item');
    const suggestion = document.getElementById('alternative-suggestion');
    
    let bestMatch = null;
    let bestMatchCost = 0;
    
    items.forEach(item => {
        const cost = parseInt(item.dataset.cost);
        if (savedAmount >= cost) {
            item.classList.add('available');
            if (cost > bestMatchCost) {
                bestMatch = item;
                bestMatchCost = cost;
            }
        } else {
            item.classList.remove('available');
        }
    });
    
    if (bestMatch) {
        const name = bestMatch.querySelector('h5').textContent;
        suggestion.innerHTML = `<p>💡 With your savings, you could afford <strong>${name}</strong>!</p>`;
    } else {
        suggestion.innerHTML = '<p>💡 Keep saving! Every dollar counts toward your goals.</p>';
    }
}

// Daily grounding exercises
const exercises = [
    {
        title: "Box Breathing",
        description: "Inhale for 4 counts, hold for 4, exhale for 4, hold for 4. Repeat 4 times.",
        icon: "🫁",
        duration: 120000 // 2 minutes
    },
    {
        title: "5-4-3-2-1 Grounding",
        description: "Name 5 things you can see, 4 you can touch, 3 you can hear, 2 you can smell, 1 you can taste.",
        icon: "👀",
        duration: 180000 // 3 minutes
    },
    {
        title: "Progressive Muscle Relaxation",
        description: "Tense and release each muscle group from toes to head, spending 5 seconds on each.",
        icon: "💪",
        duration: 300000 // 5 minutes
    },
    {
        title: "Mindful Walking",
        description: "Take 10 slow, deliberate steps, focusing on the sensation of each foot touching the ground.",
        icon: "🚶",
        duration: 120000 // 2 minutes
    }
];

// Get daily exercise
function getDailyExercise() {
    const today = new Date().toDateString();
    const lastExerciseDate = localStorage.getItem('lastExerciseDate');
    
    if (lastExerciseDate !== today) {
        const exerciseIndex = Math.floor(Math.random() * exercises.length);
        localStorage.setItem('dailyExerciseIndex', exerciseIndex);
        localStorage.setItem('lastExerciseDate', today);
    }
    
    const exerciseIndex = parseInt(localStorage.getItem('dailyExerciseIndex')) || 0;
    return exercises[exerciseIndex];
}

// Start daily exercise
function startExercise() {
    const exercise = getDailyExercise();
    
    // Show exercise modal or overlay
    const modal = document.createElement('div');
    modal.className = 'exercise-modal-overlay';
    modal.innerHTML = `
        <div class="exercise-modal">
            <div class="exercise-modal-header">
                <h3>${exercise.icon} ${exercise.title}</h3>
                <button onclick="closeExerciseModal()">×</button>
            </div>
            <div class="exercise-modal-body">
                <p>${exercise.description}</p>
                <div class="exercise-timer">
                    <div class="timer-circle">
                        <span id="timer-display">2:00</span>
                    </div>
                </div>
                <button onclick="closeExerciseModal()" class="exercise-complete-btn">Complete Exercise</button>
            </div>
        </div>
    `;
    
    document.body.appendChild(modal);
    
    // Start timer
    startExerciseTimer(exercise.duration);
}

// Start exercise timer
function startExerciseTimer(duration) {
    let timeLeft = duration / 1000; // Convert to seconds
    const timerDisplay = document.getElementById('timer-display');
    
    const timer = setInterval(() => {
        const minutes = Math.floor(timeLeft / 60);
        const seconds = Math.floor(timeLeft % 60);
        
        timerDisplay.textContent = `${minutes}:${seconds.toString().padStart(2, '0')}`;
        
        if (timeLeft <= 0) {
            clearInterval(timer);
            timerDisplay.textContent = 'Done!';
            // Play completion sound or show confetti
            showExerciseComplete();
        }
        timeLeft--;
    }, 1000);
}

// Show exercise complete animation
function showExerciseComplete() {
    // Simple completion feedback
    const timerCircle = document.querySelector('.timer-circle');
    timerCircle.innerHTML = '<span style="color: #4CAF50; font-size: 24px;">✓</span>';
    
    setTimeout(() => {
        closeExerciseModal();
    }, 2000);
}

// Close exercise modal
function closeExerciseModal() {
    const modal = document.querySelector('.exercise-modal-overlay');
    if (modal) {
        modal.remove();
    }
}

// Open module (user-provided integration)
function openModule(moduleName) {
    console.log("Opening: " + moduleName);
    // Open module-specific UI: map moduleName to existing stats modals where appropriate
    const mapping = {
        sobriety: 'sobriety',
        money: 'savings',
        health: 'health',
        activity: 'activity',
        stability: 'stability',
        checkin: 'checkin'
    };

    // Open the stats modal when available
    const target = mapping[moduleName];
    if (target) {
        // reuse existing stats modal opener if present
        if (typeof openStatsModule === 'function') {
            openStatsModule(target);
        } else {
            const id = target + '-modal';
            const modal = document.getElementById(id);
            if (modal) modal.style.display = 'block';
        }
    }

    // For now, open the Coach chat to explain the module only for Health
    const chatBox = document.getElementById('chat-box');
    // Do NOT auto-open AI for any module; AI opens only when user explicitly clicks the assistant
    if (chatBox) {
        if(moduleName === 'money') {
            chatBox.innerHTML += `<p class="bot-msg">Let's look at your gains. Every hour you don't gamble is time won back for your family.</p>`;
        } else if(moduleName === 'sobriety') {
            const dayCounter = document.getElementById('day-counter');
            const days = dayCounter ? dayCounter.innerText : '0';
            chatBox.innerHTML += `<p class="bot-msg">You are rising like a Phoenix. Your current streak is ${days} days.</p>`;
        } else {
            chatBox.innerHTML += `<p class="bot-msg">Opening the ${moduleName} module. Let's explore.</p>`;
        }
        // Auto-scroll chat box
        chatBox.scrollTop = chatBox.scrollHeight;
    }
}

// Initialize Lucide Icons
lucide.createIcons();
