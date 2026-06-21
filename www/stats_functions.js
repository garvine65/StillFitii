// Stats Module Functions
function openStatsModule(moduleType) {
    const modalId = moduleType + '-modal';
    const modal = document.getElementById(modalId);
    if (modal) {
        modal.style.display = 'block';
        // Add click outside to close
        modal.addEventListener('click', function(event) {
            if (event.target === modal) {
                closeStatsModal(modalId);
            }
        });
        // Load data for the specific module
        loadStatsModuleData(moduleType);
    } else {
        console.error("Modal not found:", modalId);
    }
}

function closeStatsModal(modalId) {
    const modal = document.getElementById(modalId);
    if (modal) {
        modal.style.display = 'none';
    }
}

function loadStatsModuleData(moduleType) {
    switch(moduleType) {
        case 'sobriety':
            // Load sobriety stats
            const currentStreak = document.getElementById('day-counter').innerText;
            document.getElementById('current-streak-display').innerText = currentStreak;
            
            const bestStreak = localStorage.getItem('bestStreak') || 0;
            document.getElementById('best-record').innerText = bestStreak;
            
            // Load other stats from localStorage
            const goodDays = localStorage.getItem('goodDays') || 0;
            const badDays = localStorage.getItem('badDays') || 0;
            document.getElementById('good-days').innerText = goodDays;
            document.getElementById('bad-days').innerText = badDays;
            
            // Load milestones
            loadMilestones();
            break;
            
        case 'savings':
            // Load savings data
            const dailySpending = localStorage.getItem('dailySpending') || 0;
            const dailyTime = localStorage.getItem('dailyTime') || 0;
            document.getElementById('daily-spending').value = dailySpending;
            document.getElementById('daily-time').value = dailyTime;
            
            // Calculate and display savings
            calculateSavings();
            break;
            
        case 'health':
            // Load mood history
            loadMoodHistory();
            // Load craving stats
            loadCravingStats();
            // Initialize daily exercise
            initializeDailyExercise();
            // Load craving journal history
            updateCravingHistory();
            break;
            
        case 'activity':
            // Load activity history
            loadActivityHistory();
            break;
            
        case 'stability':
            // Load stability ratings
            loadStabilityRatings();
            break;
            
        case 'checkin':
            // Daily check-in is ready
            break;
    }
}

// Helper functions for loading module data
function loadMilestones() {
    const milestones = JSON.parse(localStorage.getItem('milestones')) || [];
    const milestonesList = document.getElementById('milestones-list');
    milestonesList.innerHTML = milestones.map(milestone => 
        `<div class="milestone-item">${milestone.emoji} ${milestone.text}</div>`
    ).join('');
}

function loadMoodHistory() {
    const moodHistory = JSON.parse(localStorage.getItem('moodHistory')) || [];
    const moodHistoryList = document.getElementById('mood-history-list');
    moodHistoryList.innerHTML = moodHistory.slice(-5).map(entry => 
        `<div class="mood-entry">${entry.date}: ${entry.mood}</div>`
    ).join('');
}

function loadCravingStats() {
    const cravingStats = JSON.parse(localStorage.getItem('cravingStats')) || { avgDuration: 0, successRate: '0/0' };
    document.getElementById('avg-duration').innerText = cravingStats.avgDuration;
    document.getElementById('success-rate').innerText = cravingStats.successRate;
}

function loadActivityHistory() {
    const activityHistory = JSON.parse(localStorage.getItem('activityHistory')) || [];
    const activityHistoryList = document.getElementById('activity-history-list');
    activityHistoryList.innerHTML = activityHistory.slice(-10).map(entry => 
        `<div class="activity-entry">${entry.date}: ${entry.activity}</div>`
    ).join('');
}

function loadStabilityRatings() {
    const stability = JSON.parse(localStorage.getItem('stabilityRatings')) || {
        relationships: 5,
        housing: 5,
        employment: 5
    };
    
    document.getElementById('relationships-rating').value = stability.relationships;
    document.getElementById('housing-rating').value = stability.housing;
    document.getElementById('employment-rating').value = stability.employment;
    
    document.getElementById('relationships-current').textContent = stability.relationships;
    document.getElementById('housing-current').textContent = stability.housing;
    document.getElementById('employment-current').textContent = stability.employment;
}