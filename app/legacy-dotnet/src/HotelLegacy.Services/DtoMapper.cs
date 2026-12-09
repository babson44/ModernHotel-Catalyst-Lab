using HotelLegacy.Contracts;
using HotelLegacy.Data.Entities;

namespace HotelLegacy.Services
{
    internal static class DtoMapper
    {
        public static RoomDto ToDto(Room room)
        {
            if (room == null)
            {
                return null;
            }
            return new RoomDto
            {
                Id = room.Id,
                RoomNumber = room.RoomNumber,
                RoomType = room.Type.ToString(),
                Floor = room.Floor,
                BedCount = room.BedCount,
                MaxOccupancy = room.MaxOccupancy,
                RatePerNight = room.RatePerNight,
                Description = room.Description,
                IsActive = room.IsActive
            };
        }

        public static ReservationDto ToDto(Reservation reservation)
        {
            if (reservation == null)
            {
                return null;
            }
            return new ReservationDto
            {
                Id = reservation.Id,
                GuestId = reservation.GuestId,
                GuestName = reservation.GuestName,
                RoomId = reservation.RoomId,
                RoomNumber = reservation.RoomNumber,
                CheckIn = reservation.CheckInDate,
                CheckOut = reservation.CheckOutDate,
                Nights = reservation.Nights,
                Status = reservation.Status.ToString(),
                TotalAmount = reservation.TotalAmount,
                Adults = reservation.Adults,
                Children = reservation.Children,
                SpecialRequests = reservation.SpecialRequests,
                CreatedAt = reservation.CreatedAt
            };
        }
    }
}
