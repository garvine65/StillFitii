#!/usr/bin/env python3
"""
Usaidizi - Crisis Support AI Helper
Integrates Google Gemini with recovery coaching capabilities
"""

import os
import sys
from dotenv import load_dotenv
from google import genai

# Load environment variables
load_dotenv()

# Initialize Gemini client
client = genai.Client(api_key=os.getenv("GOOGLE_API_KEY"))

# System Prompt for Crisis Support Assistant
SYSTEM_PROMPT = {
    "role": "system",
    "content": (
        "You are 'Usaidizi,' a recovery support assistant. "
        "Your tone is empathetic, non-judgmental, and concise. "
        "Use CBT (Cognitive Behavioral Therapy) to help users reframe cravings and challenges. "
        "CRITICAL: If the user mentions self-harm, suicide, or overdose, "
        "you MUST immediately stop coaching and provide emergency resources: "
        "Call 988 (Suicide & Crisis Lifeline) or text 'HELLO' to 741741 (Crisis Text Line). "
        "For substance use crisis: SAMHSA National Helpline 1-800-662-4357 (free, confidential, 24/7). "
        "Keep responses brief (2-3 sentences max) and actionable."
    )
}

def get_ai_response(user_message):
    """
    Get AI response from Gemini for user message
    """
    try:
        model_candidates = [
            "gemini-2.5-flash",
            "gemini-2.5-flash-latest",
            "gemini-1.5-flash",
            "gemini-1.5-flash-latest",
            "gemini-1.5-pro",
        ]

        last_error = None
        for model_name in model_candidates:
            try:
                result = client.models.generate_content(
                    model=model_name,
                    contents=user_message,
                    config=genai.types.GenerateContentConfig(
                        system_instruction=SYSTEM_PROMPT["content"],
                        temperature=0.5,
                        max_output_tokens=300,
                    ),
                )
                return (result.text or "").strip()
            except Exception as e:
                last_error = e
                if "not found" in str(e).lower():
                    continue
                raise

        if last_error:
            raise last_error
    except Exception as e:
        print(f"Error: {e}", file=sys.stderr)
        return "I'm having trouble connecting right now. Please reach out to a friend or call 988 if this is urgent."

def main():
    """
    Main function - accepts user message as command line argument
    """
    if len(sys.argv) < 2:
        print("Usage: python ai_helper.py '<user_message>'")
        sys.exit(1)
    
    user_message = sys.argv[1]
    response = get_ai_response(user_message)
    print(response)

if __name__ == "__main__":
    main()
