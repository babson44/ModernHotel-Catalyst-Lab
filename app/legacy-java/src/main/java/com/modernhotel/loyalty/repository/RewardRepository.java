package com.modernhotel.loyalty.repository;

import java.util.List;
import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;

import com.modernhotel.loyalty.model.Reward;

public interface RewardRepository extends JpaRepository<Reward, Long> {

    Optional<Reward> findByCodeIgnoreCase(String code);

    List<Reward> findAllByOrderByPointsCostAsc();
}
