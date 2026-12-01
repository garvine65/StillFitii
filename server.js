/**
 * StillFiti — Production API Server
 *
 * Stack: Express + Supabase (PostgreSQL + Auth)
 * Hosted: Railway.app → api.stillfiti.co.ke
 *
 * Routes:
 *   /api/health
 *   /api/auth/*        — Register, Login, Google OAuth, Refresh, PIN
 *   /api/user/*        — Profile management
 *   /api/blocklists/*  — App & domain blocklists (delta sync)
 *   /api/therapists/*  — Therapist directory, inquiry, application
 *   /api/overrides/*   — 60-min cooloff unblock requests
 *   /api/telemetry/*   — Recovery events, streaks, moods
 *   /api/chat          — Sage AI Coach (Groq + Gemini fallback)
 */

require('dotenv').config();

const path         = require('path');
const express      = require('express');
const cors         = require('cors');
const helmet       = require('helmet');
const rateLimit    = require('express-rate-limit');
const Groq         = require('groq-sdk');
const { GoogleGenAI } = require('@google/genai');

const config       = require('./src/config/env');
const authRoutes       = require('./src/routes/auth.routes');
const userRoutes       = require('./src/routes/user.routes');
const blocklistRoutes  = require('./src/routes/blocklist.routes');
const therapistRoutes  = require('./src/routes/therapist.routes');
const overrideRoutes   = require('./src/routes/override.routes');
const telemetryRoutes  = require('./src/routes/telemetry.routes');
const legalRoutes      = require('./src/routes/legal.routes');
const { authMiddleware, optionalAuthMiddleware } = require('./src/middleware/auth.middleware');

const app = express();

// ─── Security Middleware ──────────────────────────────────────────────────────
app.use(helmet());

app.use(cors({
  origin: (origin, callback) => {
    // Allow: no origin (mobile apps, curl), localhost (dev), stillfiti.co.ke (prod)
    const allowed = [
      undefined,
      null,
      'http://localhost:3000',
      'http://localhost:3001',
      'http://10.0.2.2:3001',    // Android emulator → localhost
      `https://${config.DOMAIN}`,
      `https://www.${config.DOMAIN}`,
      `https://api.${config.DOMAIN}`,
      'https://stillfitii.onrender.com',
    ];
    if (!origin || allowed.includes(origin)) {
      callback(null, true);
    } else {
      callback(new Error(`CORS: Origin ${origin} not allowed`));
    }
  },
  credentials: true,
}));

app.use(express.json({ limit: '10kb' })); // Prevent large payload attacks
app.set('trust proxy', 1); // Trust Railway's proxy for rate limiter IP detection

// ─── Rate Limiters ────────────────────────────────────────────────────────────

// General API: 100 requests per 15 minutes per IP
const generalLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 100,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many requests. Please try again in a few minutes.' },
});

// AI Chat: 20 requests per 15 minutes per IP (cost protection)
const aiChatLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 20,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Rate limit reached for AI chat. Take a brief break before asking Sage again.' },
});

// Auth endpoints: 10 requests per 15 minutes per IP (brute force protection)
const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 10,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many auth attempts. Please wait before trying again.' },
});

app.use('/api/', generalLimiter);
app.use('/api/auth/login', authLimiter);
app.use('/api/auth/register', authLimiter);
app.use('/api/chat', aiChatLimiter);

// ─── Mount Routes ─────────────────────────────────────────────────────────────
app.use('/api/auth',        authRoutes);
app.use('/api/user',        userRoutes);
app.use('/api/blocklists',  blocklistRoutes);
app.use('/api/therapists',  therapistRoutes);
app.use('/api/overrides',   overrideRoutes);
app.use('/api/telemetry',   telemetryRoutes);

// ─── Static Public Assets & Landing / Legal Pages ────────────────────────────
app.use(express.static(path.join(__dirname, 'public')));
app.use('/', legalRoutes);
app.use('/api', legalRoutes);

// ─── Sage AI Coach ────────────────────────────────────────────────────────────

const SAGE_SYSTEM_PROMPT = `You are Sage, a warm and empathetic AI recovery coach built into the StillFiti app — a companion for people overcoming gambling addiction.

Your role:
- Provide short, grounded, non-judgmental support (2-4 sentences max)
- Use CBT (Cognitive Behavioral Therapy) techniques naturally — reframing, urge-surfing, reality-testing
- Celebrate wins, however small
- If a user describes a current urge, guide them through a quick coping step (e.g. the 15-minute delay, calling a safe contact, breathing)

CRITICAL SAFETY RULE — If the user mentions suicide, self-harm, or overdose:
STOP coaching immediately and respond ONLY with:
"I hear you and you matter. Please call or text 988 (Suicide & Crisis Lifeline) right now — they are free, confidential, and available 24/7. If you're in immediate danger, please call 911."

Keep every response concise, warm, and actionable. You are not a therapist — always encourage professional help for serious issues.`;

function limitToWords(text, max = 150) {
  const words = (text || '').trim().split(/\s+/);
  if (words.length <= max) return text.trim();
  return words.slice(0, max).join(' ') + '…';
}

async function askGroq(userMessage, history = []) {
  const groq = new Groq({ apiKey: config.GROQ_API_KEY });
  const messages = [
    { role: 'system', content: SAGE_SYSTEM_PROMPT },
    ...history.map(h => ({ role: h.role, content: h.content })),
    { role: 'user', content: userMessage },
  ];
  const completion = await groq.chat.completions.create({
    model: 'qwen/qwen3.8-27b',
    messages,
    temperature: 0.6,
    max_tokens: 250,
  });
  return completion.choices[0]?.message?.content?.trim() || '';
}

async function askGemini(userMessage, history = []) {
  const ai = new GoogleGenAI({ apiKey: config.GOOGLE_API_KEY });
  const historyText = history
    .map(h => `${h.role === 'user' ? 'User' : 'Sage'}: ${h.content}`)
    .join('\n');
  const fullPrompt = historyText ? `${historyText}\nUser: ${userMessage}` : userMessage;
  const response = await ai.models.generateContent({
    model: 'gemini-2.5-flash',
    contents: fullPrompt,
    config: { systemInstruction: SAGE_SYSTEM_PROMPT, temperature: 0.6, maxOutputTokens: 250 },
  });
  return response.text?.trim() || '';
}

async function getAIResponse(userMessage, history = []) {
  const errors = [];

  if (config.GROQ_API_KEY) {
    try {
      const reply = await askGroq(userMessage, history);
      if (reply) return { text: limitToWords(reply), provider: 'groq' };
    } catch (err) {
      console.error('[Sage] Groq failed:', err.message);
      errors.push(`Groq: ${err.message}`);
    }
  }

  if (config.GOOGLE_API_KEY) {
    try {
      const reply = await askGemini(userMessage, history);
      if (reply) return { text: limitToWords(reply), provider: 'gemini' };
    } catch (err) {
      console.error('[Sage] Gemini failed:', err.message);
      errors.push(`Gemini: ${err.message}`);
    }
  }

  console.warn('[Sage] All providers failed:', errors.join(' | '));
  return {
    text: "I'm here with you, but I'm having trouble connecting right now. If this is urgent, please call or text 988 — they're available 24/7.",
    provider: 'offline',
  };
}

app.post('/api/chat', optionalAuthMiddleware, async (req, res) => {
  try {
    const { message, history } = req.body;
    if (!message || typeof message !== 'string' || !message.trim()) {
      return res.status(400).json({ error: 'Message is required.' });
    }
    const { text, provider } = await getAIResponse(message.trim(), history || []);
    res.json({ response: text, provider });
  } catch (err) {
    console.error('[/api/chat] Unexpected error:', err);
    res.status(500).json({
      response: "I'm having trouble right now. Please try again or call 988 if urgent.",
      provider: 'error',
    });
  }
});

// ─── Health Check ─────────────────────────────────────────────────────────────
app.get('/api/health', (req, res) => {
  res.json({
    status: 'ok',
    version: '2.0.0',
    env: config.NODE_ENV,
    domain: config.DOMAIN,
    services: {
      groq: !!config.GROQ_API_KEY,
      gemini: !!config.GOOGLE_API_KEY,
      supabase: !!(config.SUPABASE_URL && config.SUPABASE_ANON_KEY),
    },
  });
});

// ─── 404 Handler ──────────────────────────────────────────────────────────────
app.use((req, res) => {
  res.status(404).json({ error: `Route ${req.method} ${req.path} not found.` });
});

// ─── Global Error Handler ─────────────────────────────────────────────────────
app.use((err, req, res, _next) => {
  console.error('[Server] Unhandled error:', err.message);
  res.status(500).json({ error: 'Internal server error.' });
});

// ─── Start ────────────────────────────────────────────────────────────────────
app.listen(config.PORT, () => {
  console.log(`\n🌿 StillFiti API v2.0 running on port ${config.PORT}`);
  console.log(`   Environment : ${config.NODE_ENV}`);
  console.log(`   Domain      : ${config.DOMAIN}`);
  console.log(`   Supabase    : ${config.SUPABASE_URL ? '✅ connected' : '❌ missing keys'}`);
  console.log(`   Groq        : ${config.GROQ_API_KEY ? '✅ configured' : '❌ missing'}`);
  console.log(`   Gemini      : ${config.GOOGLE_API_KEY ? '✅ configured' : '❌ missing'}`);
  console.log(`   Email (SMTP): ${config.SMTP_USER && config.SMTP_PASS ? '✅ configured' : '⚠️  NOT configured — therapist emails will be skipped'}`);
  if (!config.SMTP_USER || !config.SMTP_PASS) {
    console.warn('   ⚠️  Set SMTP_USER and SMTP_PASS in .env to enable email notifications.');
  }
  if (!config.ADMIN_EMAIL) {
    console.warn('   ⚠️  Set ADMIN_EMAIL in .env to receive therapist applications.');
  }
  console.log('');
});
