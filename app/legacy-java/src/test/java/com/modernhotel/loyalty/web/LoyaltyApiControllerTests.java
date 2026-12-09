package com.modernhotel.loyalty.web;

import static org.hamcrest.Matchers.hasSize;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

@SpringBootTest
@AutoConfigureMockMvc
class LoyaltyApiControllerTests {

    @Autowired
    private MockMvc mockMvc;

    @Test
    void listsAllSeededMembers() throws Exception {
        mockMvc.perform(get("/api/members"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(15)));
    }

    @Test
    void getsMemberByEmail() throws Exception {
        mockMvc.perform(get("/api/members/yuki.tanaka@email.com"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.firstName").value("Yuki"))
                .andExpect(jsonPath("$.tier").value("PLATINUM"));
    }

    @Test
    void unknownMemberReturns404() throws Exception {
        mockMvc.perform(get("/api/members/nobody@email.com"))
                .andExpect(status().isNotFound());
    }

    @Test
    void addingPointsRecalculatesTier() throws Exception {
        mockMvc.perform(post("/api/members/marie.dubois@email.com/points")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"points\": 4000, \"reason\": \"Stay - Deluxe room, 2 nights\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.pointsBalance").value(5250))
                .andExpect(jsonPath("$.tier").value("SILVER"));
    }
}
