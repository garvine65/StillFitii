const nodemailer = require('nodemailer');
const config = require('../config/env');

const transporter = nodemailer.createTransport({
  host: config.SMTP_HOST,
  port: config.SMTP_PORT,
  secure: config.SMTP_PORT == 465, // true for 465, false for other ports
  auth: {
    user: config.SMTP_USER,
    pass: config.SMTP_PASS,
  },
});

/**
 * Sends an email
 * @param {string} to - Recipient email
 * @param {string} subject - Email subject
 * @param {string} text - Plain text body
 * @param {string} [html] - HTML body
 */
const sendEmail = async (to, subject, text, html) => {
  if (!config.SMTP_USER || !config.SMTP_PASS) {
    console.warn('[Email Service] SMTP credentials not configured. Email skipped.');
    return;
  }

  try {
    const info = await transporter.sendMail({
      from: `"StillFiti Admin" <${config.SMTP_USER}>`,
      to,
      subject,
      text,
      html,
    });
    console.log(`[Email Service] Email sent to ${to}: ${info.messageId}`);
  } catch (error) {
    console.error('[Email Service] Failed to send email:', error);
  }
};

module.exports = {
  sendEmail,
};
