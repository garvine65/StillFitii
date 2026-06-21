# Gemini AI Crisis Helper Integration - Setup Guide

## What Has Been Done

### 1. **Python AI Helper Created** (`ai_helper.py`)

- Created a Python script that uses the Google Gemini API with your `GOOGLE_API_KEY` from the `.env` file
- Implements "usaidizi" - a recovery support assistant with:
  - Empathetic, non-judgmental tone
  - CBT (Cognitive Behavioral Therapy) techniques
  - **Critical Safety Feature**: Detects crisis keywords (self-harm, suicide, overdose) and immediately provides emergency resources:
    - 988 Crisis Line
    - Crisis Text Line: Text 'HELLO' to 741741
    - SAMHSA Helpline: 1-800-662-4357
- Model: `gemini-1.5-flash` (fast, high quality)
- Temperature: 0.5 (focused, less random)

### 2. **Node.js Server Updated** (`server.js`)

- Updated to call the Python AI helper via `child_process.exec()`
- Maintains the Express.js POST `/api/chat` endpoint
- Security: Escapes special characters in user messages
- Timeout: 30 seconds for API responses
- Error handling with graceful fallbacks and crisis line reference

### 3. **Environment Configuration** (`.env`)

- Add your `GOOGLE_API_KEY` in the `.env` file

## Next Steps to Test & Deploy

### Step 1: Verify Python & Dependencies

```bash
# Test Python installation
python --version

# Verify google-genai and python-dotenv are installed
pip list | findstr genai
pip list | findstr python-dotenv

# If not installed, run:
pip install google-genai python-dotenv
```

### Step 2: Test the AI Helper Directly

```bash
# Test the Python script
python ai_helper.py "I'm feeling a strong urge to try tonight"

# Expected output: Empathetic response from usaidizi
```

### Step 3: Start the Node.js Server

```bash
# Navigate to project directory
cd C:\Users\olwal\Desktop\StillFiti

# Start the server
node server.js

# Expected output: "AI Chat server running on port 3001"
```

### Step 4: Test the API Endpoint

Open another terminal/PowerShell and run:

```bash
curl -X POST http://localhost:3001/api/chat `
  -H "Content-Type: application/json" `
  -d '{"message": "I am struggling with cravings right now"}'

# Expected output: {"response": "Empathetic response from usaidizi..."}
```

## API Endpoint Documentation

### POST `/api/chat`

**Request:**

```json
{
  "message": "User's message asking for support"
}
```

**Response:**

```json
{
  "response": "AI response from usaidizi"
}
```

**Error Response:**

```json
{
  "response": "I'm encountered an error. Please try again or call 988 if this is urgent."
}
```

## Features & Safety

✅ **Empathetic Support**: Uses CBT techniques to help reframe cravings
✅ **Crisis Detection**: Identifies and flags self-harm/suicide/overdose mentions
✅ **Emergency Resources**: Provides 988, Crisis Text Line, and SAMHSA hotline numbers
✅ **Concise Responses**: Max 300 tokens (typically 2-3 sentences)
✅ **Error Handling**: Graceful fallbacks if API is unavailable
✅ **API Key Security**: Uses environment variables (not hardcoded)

## Troubleshooting

### Issue: "ModuleNotFoundError: No module named 'google.genai'"

**Solution**: Run `pip install google-genai python-dotenv`

### Issue: Node.js server won't start

**Solution**: Check for syntax errors, ensure Node.js is installed: `node --version`

### Issue: GOOGLE_API_KEY not found

**Solution**: Verify `.env` exists in project root with `GOOGLE_API_KEY="your_key_here"`

### Issue: Python script hangs or times out

**Solution**: Check API key validity, network connection, and Google AI API status

## Integration Points

The AI helper integrates with:

- **Frontend**: Send POST requests to `http://localhost:3001/api/chat`
- **Database**: Can store conversations (not yet implemented)
- **Mobile App**: Available through Capacitor web view
- **Analytics**: Can track crisis detections for safety monitoring

## Next Enhancement Ideas

1. Store conversation history for user progress tracking
2. Add user authentication to save recovery milestones
3. Implement analytics dashboard for crisis pattern detection
4. Add sentiment analysis to gauge user emotional state
5. Create daily check-in reminders
6. Integrate with professional counselor referral system
