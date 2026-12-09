/*
 * HotelLegacy.Web client script - jQuery 1.12 era, global functions, string-built HTML.
 * Live rate preview on the New reservation form (calls /Reservations/QuoteJson).
 */
var HotelLegacy = HotelLegacy || {};

HotelLegacy.formatMoney = function (value) {
    var n = parseFloat(value);
    if (isNaN(n)) { return ''; }
    return '$' + n.toFixed(2).replace(/\B(?=(\d{3})+(?!\d))/g, ',');
};

HotelLegacy.refreshQuote = function () {
    var panel = $('#quote-panel');
    var target = $('#quote-live');
    if (panel.length === 0) { return; }

    var roomId = $('#RoomId').val();
    var checkIn = $('#CheckInDate').val();
    var checkOut = $('#CheckOutDate').val();
    var guests = (parseInt($('#Adults').val(), 10) || 0) + (parseInt($('#Children').val(), 10) || 0);
    if (!roomId || !checkIn || !checkOut) { target.html(''); return; }

    target.html('Fetching quote...');
    $.ajax({
        url: panel.attr('data-quote-url'),
        type: 'GET',
        cache: false,
        dataType: 'json',
        data: { roomId: roomId, checkIn: checkIn, checkOut: checkOut, guests: guests || 1 },
        success: function (data) {
            var html = '';
            if (data.warning) {
                html += '<div class="text-warning">' + $('<span/>').text(data.warning).html() + '</div>';
            }
            if (data.quote) {
                html += '<strong>Live estimate: ' + HotelLegacy.formatMoney(data.quote.TotalAmount) + '</strong>' +
                        ' for ' + data.quote.Nights + ' night(s)';
            }
            if (data.available === false) {
                html += '<div class="text-danger">Room is not available for these dates.</div>';
            }
            target.html(html);
        },
        error: function (xhr) {
            var message = 'Quote unavailable';
            try { message = JSON.parse(xhr.responseText).error || message; } catch (e) { }
            target.html('<span class="text-danger">' + $('<span/>').text(message).html() + '</span>');
        }
    });
};

$(document).ready(function () {
    $('.js-quote-input').bind('change', HotelLegacy.refreshQuote);
    HotelLegacy.refreshQuote();
});
