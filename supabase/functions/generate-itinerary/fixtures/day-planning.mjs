import { buildGroupProfile } from '../preferences.mjs';

export const balancedFullDay = {
  trip: { starts_at: '2027-01-15T00:00:00+08:00', ends_at: '2027-01-15T00:00:00+08:00' },
  groupProfile: buildGroupProfile({ participantCount: 1, preferenceRows: [{ travel_pace: 'balanced' }] }),
  existingItems: [],
};

// Same full day, with two activities and two explicit meals already arranged.
export const balancedWithExisting = {
  ...balancedFullDay,
  existingItems: [
    { id: 'breakfast', category: 'Food', title: 'Breakfast', starts_at: '2027-01-15T07:00:00+08:00', ends_at: '2027-01-15T08:00:00+08:00' },
    { id: 'activity-one', category: 'Activity', title: 'Existing visit', starts_at: '2027-01-15T09:00:00+08:00', ends_at: '2027-01-15T10:00:00+08:00' },
    { id: 'lunch', category: 'Food', title: 'Lunch', starts_at: '2027-01-15T12:00:00+08:00', ends_at: '2027-01-15T13:00:00+08:00' },
    { id: 'activity-two', category: 'Activity', title: 'Existing visit', starts_at: '2027-01-15T14:00:00+08:00', ends_at: '2027-01-15T15:00:00+08:00' },
  ],
};
