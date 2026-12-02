-- Run after supabase_reservation_rejection_details_migration.sql,
-- supabase_cancellation_requests_migration.sql, and
-- supabase_gcash_manual_payments_migration.sql.

create or replace function public.dismiss_unpaid_reservation(p_reservation_id bigint)
returns void
language plpgsql
security definer set search_path = public
as $$
declare
    current_customer_id bigint;
    booking public.reservations%rowtype;
begin
    select c.id
    into current_customer_id
    from public.customers c
    join public.users u on u.id = c.user_id
    where u.auth_user_id = auth.uid()
      and u.role = 'customer'
    limit 1;

    if current_customer_id is null then
        raise exception 'Customer access required.';
    end if;

    select r.*
    into booking
    from public.reservations r
    where r.id = p_reservation_id
      and r.customer_id = current_customer_id
    for update;

    if not found then
        raise exception 'Booking not found.';
    end if;

    if booking.reservation_status <> 'pending'
       or booking.payment_status <> 'pending'
       or booking.customer_dismissed_at is not null
       or exists (
           select 1
           from public.payments pay
           where pay.reservation_id = booking.id
             and pay.payment_status in ('completed', 'pending')
       )
       or exists (
           select 1
           from public.reservation_cancellation_requests request
           where request.reservation_id = booking.id
             and request.request_status = 'pending'
       ) then
        raise exception 'Only unpaid pending bookings with no payment awaiting review can be removed.';
    end if;

    update public.reservations
    set reservation_status = 'cancelled',
        customer_dismissed_at = now(),
        updated_at = now()
    where id = booking.id;
end;
$$;

revoke all on function public.dismiss_unpaid_reservation(bigint) from public;
grant execute on function public.dismiss_unpaid_reservation(bigint) to authenticated;
