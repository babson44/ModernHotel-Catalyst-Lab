package com.modernhotel.loyalty.service;

import java.util.List;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.modernhotel.loyalty.model.Member;
import com.modernhotel.loyalty.model.PointsTransaction;
import com.modernhotel.loyalty.model.Reward;
import com.modernhotel.loyalty.model.Tier;
import com.modernhotel.loyalty.repository.MemberRepository;
import com.modernhotel.loyalty.repository.PointsTransactionRepository;
import com.modernhotel.loyalty.repository.RewardRepository;

@Service
public class LoyaltyService {

    // Legacy: field injection (Copilot upgrade should switch to constructor injection)
    @Autowired
    private MemberRepository memberRepository;

    @Autowired
    private RewardRepository rewardRepository;

    @Autowired
    private PointsTransactionRepository transactionRepository;

    @Transactional(readOnly = true)
    public List<Member> findAllMembers() {
        return memberRepository.findAllByOrderByLastNameAsc();
    }

    @Transactional(readOnly = true)
    public Member findMember(String email) {
        return memberRepository.findByEmailIgnoreCase(email)
                .orElseThrow(() -> new NotFoundException("Member not found: " + email));
    }

    @Transactional(readOnly = true)
    public List<Reward> findAllRewards() {
        return rewardRepository.findAllByOrderByPointsCostAsc();
    }

    /**
     * Adds (or, for negative values, deducts) points and recalculates the tier.
     * Tiers only go up when points are earned; they are never downgraded here.
     */
    @Transactional
    public Member addPoints(String email, int points, String reason) {
        Member member = findMember(email);
        int newBalance = member.getPointsBalance() + points;
        if (newBalance < 0) {
            throw new InsufficientPointsException("Balance cannot go below zero for " + email);
        }
        member.setPointsBalance(newBalance);
        Tier earned = Tier.forPoints(newBalance);
        if (earned.compareTo(member.getTier()) > 0) {
            member.setTier(earned);
        }
        transactionRepository.save(new PointsTransaction(member, points, reason));
        return memberRepository.save(member);
    }

    @Transactional
    public Member redeem(String email, String rewardCode) {
        Member member = findMember(email);
        Reward reward = rewardRepository.findByCodeIgnoreCase(rewardCode)
                .orElseThrow(() -> new NotFoundException("Reward not found: " + rewardCode));
        if (member.getPointsBalance() < reward.getPointsCost()) {
            throw new InsufficientPointsException(
                    "Member " + email + " has " + member.getPointsBalance()
                            + " points; reward " + reward.getCode() + " costs " + reward.getPointsCost());
        }
        member.setPointsBalance(member.getPointsBalance() - reward.getPointsCost());
        transactionRepository.save(new PointsTransaction(member, -reward.getPointsCost(),
                "Redeemed reward " + reward.getCode()));
        return memberRepository.save(member);
    }
}
