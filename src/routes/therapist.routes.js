/**
 * Therapist Directory Routes
 * 
 * - GET  /api/therapists           — search & filter verified therapists from Supabase
 * - POST /api/therapists/inquiry   — submit a confidential inquiry to a therapist
 * - POST /api/therapists/apply     — submit application to become a therapist on StillFiti
 */

const express = require('express');
const router = express.Router();
const { supabaseAdmin } = require('../services/supabase.service');
const { sendEmail } = require('../services/email.service');
const { authMiddleware, optionalAuthMiddleware } = require('../middleware/auth.middleware');
const rateLimit = require('express-rate-limit');
const config = require('../config/env');

const applyRateLimiter = rateLimit({
  windowMs: 60 * 60 * 1000, // 1 hour
  max: 3, // Limit each IP to 3 application requests per windowMs
  message: { error: 'Too many applications from this IP, please try again after an hour' },
  standardHeaders: true,
  legacyHeaders: false,
});

// Sanitize user input before embedding in HTML emails
function escapeHtml(str) {
  if (!str) return '';
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#039;');
}

// Admin-only guard middleware
function adminOnly(req, res, next) {
  const adminEmail = config.ADMIN_EMAIL || 'admin@stillfiti.co.ke';
  if (!req.user || req.user.email !== adminEmail) {
    return res.status(403).json({ error: 'Admin access required.' });
  }
  next();
}

// ─── GET /api/therapists ────────────────────────────────────────────────────
// Query params: ?specialty=&search=
router.get('/', async (req, res) => {
  try {
    const { specialty, search } = req.query;

    let query = supabaseAdmin
      .from('therapists')
      .select('*')
      .eq('is_active', true)
      .eq('is_verified', true);

    const { data: therapists, error } = await query;

    if (error) {
      console.error('[Therapists] Fetch error:', error.message);
      return res.status(500).json({ error: 'Failed to retrieve therapist directory.' });
    }

    let results = therapists || [];

    // Filter by specialty (client-side filter since PostgreSQL array containment is tricky)
    if (specialty && specialty !== 'All') {
      results = results.filter(t =>
        t.specialties && t.specialties.some(s =>
          s.toLowerCase().includes(specialty.toLowerCase())
        )
      );
    }

    // Filter by search term
    if (search) {
      const q = search.toLowerCase();
      results = results.filter(t =>
        (t.name && t.name.toLowerCase().includes(q)) ||
        (t.specialties && t.specialties.some(s => s.toLowerCase().includes(q))) ||
        (t.bio && t.bio.toLowerCase().includes(q)) ||
        (t.location && t.location.toLowerCase().includes(q))
      );
    }

    res.json({
      success: true,
      count: results.length,
      therapists: results,
    });
  } catch (err) {
    console.error('[Therapists] Unexpected error:', err);
    res.status(500).json({ error: 'Failed to retrieve therapist directory.' });
  }
});

// ─── POST /api/therapists/inquiry ───────────────────────────────────────────
// Body: { therapistId, userName, userEmail, message, preferredContact? }
router.post('/inquiry', optionalAuthMiddleware, async (req, res) => {
  try {
    const { therapistId, userName, userEmail, message, preferredContact } = req.body;

    if (!therapistId || !userEmail || !message) {
      return res.status(400).json({ error: 'therapistId, userEmail, and message are required.' });
    }

    const { data: inquiry, error } = await supabaseAdmin
      .from('therapist_inquiries')
      .insert({
        therapist_id: therapistId,
        user_id: req.user ? req.user.id : null,
        user_email: userEmail,
        user_name: userName || (req.user ? req.user.metadata.username : 'Anonymous'),
        message,
        preferred_contact: preferredContact || 'email',
        status: 'pending',
      })
      .select('id')
      .single();

    if (error) {
      console.error('[Therapists] Inquiry insert error:', error.message);
      return res.status(500).json({ error: 'Failed to submit inquiry.' });
    }

    console.log(`[Therapist Inquiry] To: ${therapistId} | From: ${userEmail}`);

    res.status(201).json({
      success: true,
      message: 'Inquiry transmitted successfully. The therapist will reach out shortly.',
      inquiryId: inquiry.id,
    });
  } catch (err) {
    console.error('[Therapists] Inquiry error:', err);
    res.status(500).json({ error: 'Failed to submit inquiry.' });
  }
});

// ─── POST /api/therapists/apply ─────────────────────────────────────────────
// Body: { name, email, title, licenseNumber, phone, specialties, bio, location, isVirtual, hourlyRate, bookingUrl }
// Registers therapist applicant with is_verified = false, is_active = false for admin credential verification
router.post('/apply', applyRateLimiter, optionalAuthMiddleware, async (req, res) => {
  try {
    const {
      name,
      email,
      title,
      licenseNumber,
      phone,
      specialties,
      bio,
      location,
      isVirtual,
      hourlyRate,
      bookingUrl,
    } = req.body;

    if (!email || !name || !title) {
      return res.status(400).json({ error: 'Name, email, and professional title are required.' });
    }
    if (name.length > 100) {
      return res.status(400).json({ error: 'Name must be 100 characters or fewer.' });
    }
    if (bio && bio.length > 2000) {
      return res.status(400).json({ error: 'Bio must be 2000 characters or fewer.' });
    }

    const formatSpecialties = Array.isArray(specialties) && specialties.length > 0
      ? specialties
      : ['General Addiction Care'];

    const applicationBio = bio
      ? `${bio}\n\n[License / Reg ID: ${licenseNumber || 'Not provided'}]`
      : `Application submitted via StillFitii app.\nLicense / Reg ID: ${licenseNumber || 'N/A'}`;

    // 1. Insert into therapists table as pending (unverified & inactive)
    const { data: newTherapist, error: therapistErr } = await supabaseAdmin
      .from('therapists')
      .insert({
        name,
        title,
        email,
        phone: phone || null,
        bio: applicationBio,
        approach: 'Integrative Addiction Therapy (Pending Review)',
        specialties: formatSpecialties,
        languages: ['English'],
        location: location || 'Virtual / Telehealth',
        is_virtual: isVirtual !== undefined ? Boolean(isVirtual) : true,
        booking_url: bookingUrl || 'https://stillfiti.co.ke',
        hourly_rate: hourlyRate || '$100 - $150',
        rating: 5.0,
        review_count: 0,
        experience_years: 1,
        is_verified: false, // Pending admin credential verification
        is_active: false,   // Hidden from public directory until approved by admin
      })
      .select('id')
      .single();

    if (therapistErr) {
      console.error('[Therapists] Application insert into therapists failed:', therapistErr.message);
    }

    // 2. Insert into therapist_inquiries for administrative audit
    const adminMessage = `NEW THERAPIST APPLICATION:\nName: ${name}\nTitle: ${title}\nLicense ID: ${licenseNumber || 'N/A'}\nEmail: ${email}\nPhone: ${phone || 'N/A'}\nSpecialties: ${formatSpecialties.join(', ')}\nBio: ${bio || 'None'}\n\nTo approve this therapist, verify their credentials and update in Supabase:\nUPDATE public.therapists SET is_verified = true, is_active = true WHERE email = '${email}';`;

    const { data: inquiry, error: inquiryErr } = await supabaseAdmin
      .from('therapist_inquiries')
      .insert({
        therapist_id: newTherapist ? newTherapist.id : null,
        user_id: req.user ? req.user.id : null,
        user_email: email,
        user_name: name,
        message: adminMessage,
        preferred_contact: 'email',
        status: 'pending',
      })
      .select('id')
      .single();

    if (inquiryErr) {
      console.error('[Therapists] Application inquiry insert error:', inquiryErr.message);
    }

    const adminEmail = config.ADMIN_EMAIL || 'admin@stillfiti.co.ke';
    console.log(`[Therapist Application] Received from ${name} (${email}) | License: ${licenseNumber || 'N/A'} → Notification logged for ${adminEmail}`);

    await sendEmail(
      adminEmail,
      `New Therapist Application: ${name}`,
      adminMessage,
      `<p><strong>NEW THERAPIST APPLICATION</strong></p>
       <p><strong>Name:</strong> ${escapeHtml(name)}<br/>
       <strong>Title:</strong> ${escapeHtml(title)}<br/>
       <strong>License ID:</strong> ${escapeHtml(licenseNumber) || 'N/A'}<br/>
       <strong>Email:</strong> ${escapeHtml(email)}<br/>
       <strong>Phone:</strong> ${escapeHtml(phone) || 'N/A'}<br/>
       <strong>Specialties:</strong> ${formatSpecialties.map(escapeHtml).join(', ')}</p>
       <p><strong>Bio:</strong><br/>${escapeHtml(bio) || 'None'}</p>
       <hr/>
       <p>To approve this therapist, verify their credentials and update in Supabase or use the Admin API:</p>
       <code>UPDATE public.therapists SET is_verified = true, is_active = true WHERE email = '${escapeHtml(email)}';</code>`
    );

    res.status(201).json({
      success: true,
      message: `Application received! Our credential team (${adminEmail}) will verify your license and activate your verified profile shortly.`,
      applicationId: inquiry ? inquiry.id : (newTherapist ? newTherapist.id : null),
    });
  } catch (err) {
    console.error('[Therapists] Application error:', err);
    res.status(500).json({ error: 'Failed to submit therapist application.' });
  }
});

// ─── ADMIN: GET /api/therapists/pending ────────────────────────────────────
// Retrieve unverified therapist applications for admin credential review
router.get('/pending', authMiddleware, async (req, res) => {
  try {
    const { data: pending, error } = await supabaseAdmin
      .from('therapists')
      .select('*')
      .eq('is_verified', false)
      .order('created_at', { ascending: false });

    if (error) {
      console.error('[Therapists Admin] Pending fetch error:', error.message);
      return res.status(500).json({ error: 'Failed to fetch pending applications.' });
    }

    res.json({
      success: true,
      count: (pending || []).length,
      pendingTherapists: pending || [],
    });
  } catch (err) {
    console.error('[Therapists Admin] Pending error:', err);
    res.status(500).json({ error: 'Failed to fetch pending applications.' });
  }
});

// ─── ADMIN: POST /api/therapists/verify/:id ─────────────────────────────────
// Verify credential and activate therapist profile in global directory
router.post('/verify/:id', authMiddleware, adminOnly, async (req, res) => {
  try {
    const { id } = req.params;

    const { data, error } = await supabaseAdmin
      .from('therapists')
      .update({
        is_verified: true,
        is_active: true,
      })
      .eq('id', id)
      .select('*')
      .single();

    if (error) {
      console.error('[Therapists Admin] Verify error:', error.message);
      return res.status(500).json({ error: 'Failed to verify therapist.' });
    }

    console.log(`[Therapists Admin] Therapist ${data.name} (${data.email}) verified & activated.`);

    res.json({
      success: true,
      message: `Therapist ${data.name} has been verified and activated in the public directory.`,
      therapist: data,
    });
  } catch (err) {
    console.error('[Therapists Admin] Verify error:', err);
    res.status(500).json({ error: 'Failed to verify therapist.' });
  }
});

// ─── ADMIN: DELETE /api/therapists/reject/:id ───────────────────────────────
// Reject an unverified therapist application
router.delete('/reject/:id', authMiddleware, adminOnly, async (req, res) => {
  try {
    const { id } = req.params;

    const { error } = await supabaseAdmin
      .from('therapists')
      .delete()
      .eq('id', id)
      .eq('is_verified', false);

    if (error) {
      console.error('[Therapists Admin] Reject error:', error.message);
      return res.status(500).json({ error: 'Failed to reject application.' });
    }

    res.json({
      success: true,
      message: 'Application rejected and removed.',
    });
  } catch (err) {
    console.error('[Therapists Admin] Reject error:', err);
    res.status(500).json({ error: 'Failed to reject application.' });
  }
});

module.exports = router;

