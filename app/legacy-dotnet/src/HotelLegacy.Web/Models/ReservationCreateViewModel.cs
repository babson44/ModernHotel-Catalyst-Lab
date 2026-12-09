using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using System.Web.Mvc;
using HotelLegacy.Contracts;

namespace HotelLegacy.Web.Models
{
    public class ReservationCreateViewModel
    {
        public ReservationCreateViewModel()
        {
            Adults = 1;
            Guests = new List<SelectListItem>();
            Rooms = new List<SelectListItem>();
        }

        [Required]
        [Display(Name = "Guest")]
        public int? GuestId { get; set; }

        [Required]
        [Display(Name = "Room")]
        public int? RoomId { get; set; }

        [Required]
        [DataType(DataType.Date)]
        [Display(Name = "Check-in")]
        [DisplayFormat(DataFormatString = "{0:yyyy-MM-dd}", ApplyFormatInEditMode = true)]
        public DateTime? CheckInDate { get; set; }

        [Required]
        [DataType(DataType.Date)]
        [Display(Name = "Check-out")]
        [DisplayFormat(DataFormatString = "{0:yyyy-MM-dd}", ApplyFormatInEditMode = true)]
        public DateTime? CheckOutDate { get; set; }

        [Range(1, 6)]
        public int Adults { get; set; }

        [Range(0, 6)]
        public int Children { get; set; }

        [StringLength(500)]
        [Display(Name = "Special requests")]
        public string SpecialRequests { get; set; }

        public IList<SelectListItem> Guests { get; set; }
        public IList<SelectListItem> Rooms { get; set; }

        public RateQuote Quote { get; set; }
        public string QuoteWarning { get; set; }
    }
}
