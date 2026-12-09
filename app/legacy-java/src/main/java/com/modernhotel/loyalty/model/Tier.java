package com.modernhotel.loyalty.model;

/**
 * Loyalty tiers. Thresholds are based on the member's points balance:
 * BRONZE from 0, SILVER from 5,000, GOLD from 15,000, PLATINUM from 40,000 points.
 */
public enum Tier {
    BRONZE(0),
    SILVER(5000),
    GOLD(15000),
    PLATINUM(40000);

    private final int threshold;

    Tier(int threshold) {
        this.threshold = threshold;
    }

    public int getThreshold() {
        return threshold;
    }

    public static Tier forPoints(int points) {
        Tier result = BRONZE;
        for (Tier tier : values()) {
            if (points >= tier.threshold) {
                result = tier;
            }
        }
        return result;
    }
}
