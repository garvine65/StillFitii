const express = require('express');
const cors = require('cors');
const fetch = require('node-fetch');
const { exec } = require('child_process');
const util = require('util');

const execPromise = util.promisify(exec);

const app = express();
const PORT = process.env.PORT || 3001;

// Middleware
app.use(cors());
app.use(express.json());

function limitToWords(text, maxWords) {
    const words = text.trim().split(/\s+/);
    if (words.length <= maxWords) return text.trim();
    return words.slice(0, maxWords).join(' ') + '…';
}

// Get AI response from Groq via Python helper
async function getAIResponse(userMessage) {
    try {
        // Call Python AI helper script
        const { stdout, stderr } = await execPromise(`python -u ai_helper.py "${userMessage.replace(/"/g, '\\"')}"`, {
            cwd: __dirname,
            timeout: 60000
        });
        
        if (stderr) {
            console.error('Python Helper Error:', stderr);
        }
        
        const raw = stdout.trim() || "I'm having trouble processing your message right now. Please try again.";
        return limitToWords(raw, 150);
    } catch (error) {
        console.error('AI Response Error:', error);
        return limitToWords("I'm having trouble connecting right now. Please reach out to a friend or call 988 if this is urgent.", 150);
    }
}

// AI Chat endpoint
app.post('/api/chat', async (req, res) => {
    try {
        const { message } = req.body;
        
        if (!message) {
            return res.status(400).json({ error: "Message is required" });
        }

        const aiResponse = await getAIResponse(message);
        res.json({ response: aiResponse });

    } catch (error) {
        console.error('AI Chat Error:', error);
        res.status(500).json({
            response: "I'm encountered an error. Please try again or call 988 if this is urgent."
        });
    }
});

app.listen(PORT, () => {
    console.log(`AI Chat server running on port ${PORT}`);
});
