package com.modernhotel.loyalty.web;

import java.util.List;

import javax.validation.Valid;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.modernhotel.loyalty.model.Member;
import com.modernhotel.loyalty.model.Reward;
import com.modernhotel.loyalty.service.LoyaltyService;

@RestController
@RequestMapping("/api")
public class LoyaltyApiController {

    @Autowired
    private LoyaltyService loyaltyService;

    @GetMapping("/members")
    public List<Member> listMembers() {
        return loyaltyService.findAllMembers();
    }

    @GetMapping("/members/{email}")
    public Member getMember(@PathVariable("email") String email) {
        return loyaltyService.findMember(email);
    }

    @PostMapping("/members/{email}/points")
    public Member addPoints(@PathVariable("email") String email, @Valid @RequestBody PointsRequest request) {
        return loyaltyService.addPoints(email, request.getPoints(), request.getReason());
    }

    @GetMapping("/rewards")
    public List<Reward> listRewards() {
        return loyaltyService.findAllRewards();
    }

    @PostMapping("/members/{email}/redeem/{rewardCode}")
    public Member redeem(@PathVariable("email") String email, @PathVariable("rewardCode") String rewardCode) {
        return loyaltyService.redeem(email, rewardCode);
    }
}
