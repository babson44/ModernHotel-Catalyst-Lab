package com.modernhotel.loyalty.repository;

import org.springframework.data.jpa.repository.JpaRepository;

import com.modernhotel.loyalty.model.PointsTransaction;

public interface PointsTransactionRepository extends JpaRepository<PointsTransaction, Long> {
}
