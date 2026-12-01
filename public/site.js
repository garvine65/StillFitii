/* StillFiti Public Site Scripts — CSP compliant (external script, no inline handlers) */
document.addEventListener('DOMContentLoaded', () => {
  const menuBtn = document.getElementById('mobile-menu-btn');
  const drawer = document.getElementById('mobile-drawer');
  if (menuBtn && drawer) {
    menuBtn.addEventListener('click', () => {
      const isOpen = drawer.classList.toggle('is-open');
      menuBtn.setAttribute('aria-expanded', String(isOpen));
    });
  }

  // Handle support contact form
  const supportForm = document.getElementById('support-form');
  if (supportForm) {
    supportForm.addEventListener('submit', async (e) => {
      e.preventDefault();
      const status = document.getElementById('support-status');
      const submitBtn = supportForm.querySelector('button[type="submit"]');
      const payload = {
        name: document.getElementById('contact-name').value.trim(),
        email: document.getElementById('contact-email').value.trim(),
        topic: document.getElementById('contact-topic').value,
        message: document.getElementById('contact-message').value.trim(),
      };

      submitBtn.disabled = true;
      submitBtn.textContent = 'Sending...';
      status.className = 'form-status';
      status.textContent = '';

      try {
        const res = await fetch('/api/contact', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload),
        });
        const data = await res.json();
        if (!res.ok) throw new Error(data.error || 'Could not send message.');
        status.className = 'form-status is-success';
        status.textContent = data.message || 'Thank you! Our support team received your message and will reply shortly.';
        supportForm.reset();
      } catch (err) {
        status.className = 'form-status is-error';
        status.textContent = err.message || 'Failed to send message. Please email support@stillfiti.co.ke directly.';
      } finally {
        submitBtn.disabled = false;
        submitBtn.textContent = 'Send Message';
      }
    });
  }

  // Handle account deletion request form
  const deleteForm = document.getElementById('delete-account-form');
  if (deleteForm) {
    deleteForm.addEventListener('submit', async (e) => {
      e.preventDefault();
      const status = document.getElementById('delete-status');
      const submitBtn = deleteForm.querySelector('button[type="submit"]');
      const payload = {
        email: document.getElementById('delete-email').value.trim(),
        reason: document.getElementById('delete-reason').value.trim(),
        confirmText: document.getElementById('delete-confirm').value.trim(),
      };

      if (payload.confirmText.toUpperCase() !== 'DELETE') {
        status.className = 'form-status is-error';
        status.textContent = 'Please type DELETE in the confirmation box to proceed.';
        return;
      }

      submitBtn.disabled = true;
      submitBtn.textContent = 'Submitting Request...';
      status.className = 'form-status';
      status.textContent = '';

      try {
        const res = await fetch('/api/delete-account-request', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload),
        });
        const data = await res.json();
        if (!res.ok) throw new Error(data.error || 'Could not submit deletion request.');
        status.className = 'form-status is-success';
        status.textContent = data.message || 'Deletion request submitted. All account data will be permanently erased within 48 hours.';
        deleteForm.reset();
      } catch (err) {
        status.className = 'form-status is-error';
        status.textContent = err.message || 'Failed to submit request. Please email admin@stillfiti.co.ke.';
      } finally {
        submitBtn.disabled = false;
        submitBtn.textContent = 'Submit Deletion Request';
      }
    });
  }

  // Handle therapist web application form
  const therapistForm = document.getElementById('therapist-apply-form');
  if (therapistForm) {
    therapistForm.addEventListener('submit', async (e) => {
      e.preventDefault();
      const status = document.getElementById('therapist-status');
      const submitBtn = therapistForm.querySelector('button[type="submit"]');
      const specialtiesRaw = document.getElementById('th-specialties').value;
      const specialties = specialtiesRaw
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean);

      const payload = {
        name: document.getElementById('th-name').value.trim(),
        email: document.getElementById('th-email').value.trim(),
        title: document.getElementById('th-title').value.trim(),
        licenseNumber: document.getElementById('th-license').value.trim(),
        phone: document.getElementById('th-phone').value.trim(),
        location: document.getElementById('th-location').value.trim(),
        specialties: specialties.length ? specialties : ['Gambling Addiction'],
        bio: document.getElementById('th-bio').value.trim(),
        isVirtual: true,
      };

      submitBtn.disabled = true;
      submitBtn.textContent = 'Submitting Application...';
      status.className = 'form-status';
      status.textContent = '';

      try {
        const res = await fetch('/api/therapists/apply', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload),
        });
        const data = await res.json();
        if (!res.ok) throw new Error(data.error || 'Could not submit application.');
        status.className = 'form-status is-success';
        status.textContent = data.message || 'Application received! Our team will verify your credentials shortly.';
        therapistForm.reset();
      } catch (err) {
        status.className = 'form-status is-error';
        status.textContent = err.message || 'Failed to submit application. Please email admin@stillfiti.co.ke.';
      } finally {
        submitBtn.disabled = false;
        submitBtn.textContent = 'Submit Therapist Application';
      }
    });
  }
});
