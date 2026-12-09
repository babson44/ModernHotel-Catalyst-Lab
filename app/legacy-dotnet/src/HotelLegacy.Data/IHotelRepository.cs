using System;
using System.Collections.Generic;
using HotelLegacy.Data.Entities;

namespace HotelLegacy.Data
{
    public interface IHotelRepository
    {
        /// <summary>"Sql" or "Xml".</summary>
        string DataMode { get; }

        /// <summary>True in Xml (reporting) mode - create/update operations are not supported.</summary>
        bool IsReadOnly { get; }

        IList<Room> GetRooms();
        Room GetRoom(int id);
        Room GetRoomByNumber(string roomNumber);

        IList<Guest> GetGuests();
        Guest GetGuest(int id);

        IList<Reservation> GetReservations();
        IList<Reservation> GetReservationsForGuest(int guestId);
        IList<Reservation> GetReservationsForRoom(int roomId);
        Reservation GetReservation(int id);

        IList<RoomRate> GetRoomRates();

        bool IsRoomAvailable(int roomId, DateTime checkIn, DateTime checkOut);

        OccupancySummary GetOccupancy(DateTime asOfDate);

        /// <summary>Inserts the reservation and returns the new identity value.</summary>
        int CreateReservation(Reservation reservation);
    }
}
