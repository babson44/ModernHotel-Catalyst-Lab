using System;
using System.Collections.Generic;
using HotelLegacy.Contracts;
using HotelLegacy.Data.Entities;

namespace HotelLegacy.Services
{
    /// <summary>
    /// Deterministic nightly rate engine:
    ///  - base nightly rate = the room's rack rate (falls back to the RoomRates base rate for the room type)
    ///  - Friday and Saturday nights get the room type's weekend uplift (%)
    ///  - length-of-stay discount: 3-6 nights = 5%, 7+ nights = 10%
    /// </summary>
    public static class RateCalculator
    {
        public const string Currency = "USD";

        private static readonly Dictionary<RoomType, RoomRate> DefaultRates = new Dictionary<RoomType, RoomRate>
        {
            { RoomType.Standard,  new RoomRate { Type = RoomType.Standard,  TypeName = "Standard",  BaseRate = 129.00m, WeekendUpliftPercent = 10m } },
            { RoomType.Deluxe,    new RoomRate { Type = RoomType.Deluxe,    TypeName = "Deluxe",    BaseRate = 199.00m, WeekendUpliftPercent = 15m } },
            { RoomType.Suite,     new RoomRate { Type = RoomType.Suite,     TypeName = "Suite",     BaseRate = 349.00m, WeekendUpliftPercent = 20m } },
            { RoomType.Penthouse, new RoomRate { Type = RoomType.Penthouse, TypeName = "Penthouse", BaseRate = 799.00m, WeekendUpliftPercent = 25m } }
        };

        public static RoomRate FindRate(IEnumerable<RoomRate> rates, RoomType type)
        {
            if (rates != null)
            {
                foreach (var rate in rates)
                {
                    if (rate.Type == type)
                    {
                        return rate;
                    }
                }
            }

            RoomRate fallback;
            return DefaultRates.TryGetValue(type, out fallback) ? fallback : DefaultRates[RoomType.Standard];
        }

        public static decimal LengthOfStayDiscountPercent(int nights)
        {
            if (nights >= 7)
            {
                return 10m;
            }
            if (nights >= 3)
            {
                return 5m;
            }
            return 0m;
        }

        public static RateQuote Calculate(Room room, RoomRate rate, DateTime checkIn, DateTime checkOut, int guests)
        {
            if (room == null)
            {
                throw new ArgumentNullException("room");
            }
            if (rate == null)
            {
                rate = FindRate(null, room.Type);
            }

            var start = checkIn.Date;
            var end = checkOut.Date;
            var nights = (end - start).Days;
            if (nights <= 0)
            {
                throw new ArgumentException("Check-out must be after check-in.");
            }

            var nightly = room.RatePerNight > 0 ? room.RatePerNight : rate.BaseRate;
            var upliftPercent = rate.WeekendUpliftPercent;
            var weekendNights = 0;
            var subtotal = 0m;

            for (var night = start; night < end; night = night.AddDays(1))
            {
                if (night.DayOfWeek == DayOfWeek.Friday || night.DayOfWeek == DayOfWeek.Saturday)
                {
                    weekendNights++;
                    subtotal += Math.Round(nightly * (1m + upliftPercent / 100m), 2, MidpointRounding.AwayFromZero);
                }
                else
                {
                    subtotal += nightly;
                }
            }

            var discountPercent = LengthOfStayDiscountPercent(nights);
            var discount = Math.Round(subtotal * discountPercent / 100m, 2, MidpointRounding.AwayFromZero);

            var quote = new RateQuote
            {
                RoomNumber = room.RoomNumber,
                RoomType = room.Type.ToString(),
                CheckIn = start,
                CheckOut = end,
                Nights = nights,
                Guests = guests,
                BaseNightlyRate = nightly,
                WeekendNights = weekendNights,
                WeekendUpliftPercent = upliftPercent,
                Subtotal = subtotal,
                LengthOfStayDiscountPercent = discountPercent,
                DiscountAmount = discount,
                TotalAmount = subtotal - discount,
                Currency = Currency,
                IsAvailable = true,
                Message = "Quote valid for 24 hours.",
                QuotedAtUtc = DateTime.UtcNow
            };

            if (guests > room.MaxOccupancy)
            {
                quote.IsAvailable = false;
                quote.Message = string.Format("Room {0} sleeps at most {1} guests.", room.RoomNumber, room.MaxOccupancy);
            }
            else if (!room.IsActive)
            {
                quote.IsAvailable = false;
                quote.Message = string.Format("Room {0} is out of service.", room.RoomNumber);
            }

            return quote;
        }
    }
}
