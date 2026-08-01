/**
 * StillFiti – Sage AI Coach Backend
 * 
 * Providers (in order of priority):
 *   1. Groq  — fast, llama-based (primary)
 *   2. Google Gemini — reliable fallback
 * 
 * Endpoint: POST /api/chat
 * Body:     { message: string, history?: [{role, content}] }
 * Response: { response: string, provider: string }
 */

require('dotenv').config();
const express = require('express');
const cors    = require('cors');
const Groq    = require('groq-sdk');

const app  = express();
const PORT = process.env.PORT || 3001;

app.use(cors());
app.use(express.json());

// ─── Sage system prompt ───────────────────────────────────────────────────────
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

// ─── Utility ─────────────────────────────────────────────────────────────────
function limitToWords(text, max = 150) {
  const words = (text || '').trim().split(/\s+/);
  if (words.length <= max) return text.trim();
  return words.slice(0, max).join(' ') + '…';
}

// ─── Groq provider ───────────────────────────────────────────────────────────
async function askGroq(userMessage, history = []) {
  const groq = new Groq({ apiKey: process.env.GROQ_API_KEY });

  const messages = [
    { role: 'system', content: SAGE_SYSTEM_PROMPT },
    ...history.map(h => ({ role: h.role, content: h.content })),
    { role: 'user',   content: userMessage },
  ];

  const completion = await groq.chat.completions.create({
    model:       'llama-3.3-70b-versatile',
    messages,
    temperature: 0.6,
    max_tokens:  250,
  });

  return completion.choices[0]?.message?.content?.trim() || '';
}

// ─── Gemini provider ──────────────────────────────────────────────────────────
async function askGemini(userMessage, history = []) {
  const { GoogleGenAI } = await import('@google/genai').catch(() => {
    throw new Error('Gemini SDK not installed. Run: npm install @google/genai');
  });

  const ai = new GoogleGenAI({ apiKey: process.env.GOOGLE_API_KEY });

  // Build a single prompt combining history + new message
  const historyText = history
    .map(h => `${h.role === 'user' ? 'User' : 'Sage'}: ${h.content}`)
    .join('\n');
  const fullPrompt = historyText
    ? `${historyText}\nUser: ${userMessage}`
    : userMessage;

  const response = await ai.models.generateContent({
    model:  'gemini-2.0-flash',
    contents: fullPrompt,
    config: {
      systemInstruction: SAGE_SYSTEM_PROMPT,
      temperature:       0.6,
      maxOutputTokens:   250,
    },
  });

  return response.text?.trim() || '';
}

// ─── Main AI router ───────────────────────────────────────────────────────────
async function getAIResponse(userMessage, history = []) {
  const errors = [];

  // 1. Try Groq first (fastest)
  if (process.env.GROQ_API_KEY) {
    try {
      const reply = await askGroq(userMessage, history);
      if (reply) {
        console.log('[Sage] Responded via Groq');
        return { text: limitToWords(reply), provider: 'groq' };
      }
    } catch (err) {
      console.error('[Sage] Groq failed:', err.message);
      errors.push(`Groq: ${err.message}`);
    }
  }

  // 2. Fall back to Gemini
  if (process.env.GOOGLE_API_KEY) {
    try {
      const reply = await askGemini(userMessage, history);
      if (reply) {
        console.log('[Sage] Responded via Gemini');
        return { text: limitToWords(reply), provider: 'gemini' };
      }
    } catch (err) {
      console.error('[Sage] Gemini failed:', err.message);
      errors.push(`Gemini: ${err.message}`);
    }
  }

  // 3. Offline fallback
  console.warn('[Sage] All providers failed:', errors.join(' | '));
  return {
    text: "I'm here with you, but I'm having trouble connecting right now. If this is urgent, please call or text 988 — they're available 24/7.",
    provider: 'offline',
  };
}

// ─── Routes ───────────────────────────────────────────────────────────────────
app.post('/api/chat', async (req, res) => {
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

// Health check
app.get('/api/health', (req, res) => {
  res.json({
    status:  'ok',
    groq:    !!process.env.GROQ_API_KEY,
    gemini:  !!process.env.GOOGLE_API_KEY,
  });
});

app.listen(PORT, () => {
  console.log(`\n🌿 StillFiti Sage server running on port ${PORT}`);
  console.log(`   Groq   key: ${process.env.GROQ_API_KEY  ? '✅ configured' : '❌ missing'}`);
  console.log(`   Gemini key: ${process.env.GOOGLE_API_KEY ? '✅ configured' : '❌ missing'}\n`);
});
