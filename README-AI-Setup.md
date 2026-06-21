# StillFiti Recovery App - Backend Setup

This backend server provides AI-powered chat support for the StillFiti addiction recovery app.

## Setup Instructions

### 1. Install Dependencies

First, install the backend dependencies:

```bash
cd "c:\Users\olwal\Desktop\StillFiti"
npm install --package-lock-only --package-lock package-server.json
```

### 2. Start the Backend Server

```bash
# Start the AI chat server
node server.js
```

The server will run on `http://localhost:3001`

### 3. Start the Frontend

In a separate terminal, start the web app:

```bash
cd "c:\Users\olwal\Desktop\StillFiti\www"
python -m http.server 8000
```

### 4. Access the App

Open your browser to `http://localhost:8000`

## How It Works

- The backend server (`server.js`) handles AI chat requests
- It uses a free AI service (Hugging Face) for recovery coaching
- The frontend calls the backend API instead of using mock responses
- If the AI service is unavailable, it falls back to supportive messages

## Customization Options

### Using OpenAI (Recommended for Production)

To use OpenAI's GPT models for better responses:

1. Get an OpenAI API key from https://platform.openai.com/
2. Update `server.js` to use OpenAI:

```javascript
const response = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
        'Content-Type': 'application/json',
        'Authorization': `Bearer YOUR_OPENAI_API_KEY`
    },
    body: JSON.stringify({
        model: 'gpt-3.5-turbo',
        messages: [
            {
                role: 'system',
                content: systemPrompt
            },
            {
                role: 'user',
                content: message
            }
        ],
        max_tokens: 150,
        temperature: 0.7
    })
});
```

### Using Google Gemini

For Google's Gemini AI:

```javascript
const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/gemini-pro:generateContent?key=YOUR_GEMINI_API_KEY`, {
    method: 'POST',
    headers: {
        'Content-Type': 'application/json'
    },
    body: JSON.stringify({
        contents: [{
            parts: [{
                text: systemPrompt + "\n\nUser: " + message
            }]
        }]
    })
});
```

## Deployment

For production deployment:

1. Set up the backend on a server (Heroku, Railway, Vercel, etc.)
2. Update the frontend API URL to point to your deployed backend
3. Add proper error handling and rate limiting
4. Consider adding user authentication if needed

## Features

- Real AI-powered recovery coaching
- Context-aware responses
- Fallback support when AI is unavailable
- CORS enabled for web app integration
- Easy to customize with different AI providers