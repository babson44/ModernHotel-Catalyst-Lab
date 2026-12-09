package com.modernhotel.loyalty.web;

import java.util.Date;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;

import com.modernhotel.loyalty.integration.ReservationsClient;
import com.modernhotel.loyalty.service.LoyaltyService;

@Controller
public class HomeController {

    @Autowired
    private LoyaltyService loyaltyService;

    @Autowired
    private ReservationsClient reservationsClient;

    @Value("${hotel.name:Grand Azure Hotel}")
    private String hotelName;

    @GetMapping("/")
    public String index(Model model) {
        model.addAttribute("hotelName", hotelName);
        model.addAttribute("members", loyaltyService.findAllMembers());
        model.addAttribute("rewards", loyaltyService.findAllRewards());
        model.addAttribute("reservationsStatus", reservationsClient.checkHealth());
        model.addAttribute("generatedAt", new Date());
        return "index";
    }
}
