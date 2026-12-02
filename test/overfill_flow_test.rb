# frozen_string_literal: true

require_relative "test_helper"

class OverfillFlowTest < Minitest::Test
  include TestFactory

  def test_overfilled_lpg_record_blocks_release_then_drain_and_release
    cyl = lpg_cylinder(code: "T-OF-1")
    svc = service_for(cyl)
    req = lpg_request(code: "T-OF-1", ambient_temp_c: 40.0)
    # 40℃ 修正上限 14.561; 毛重31.7 - 皮重16.5 = 净重15.2 -> 超装
    record = svc.fill!(req, gross_weight_kg: 31.7, id: "F-OF-1")
    assert record.overfilled?
    assert_equal 15.2, record.net_kg
    assert_equal 14.561, record.limit_kg

    assert_raises(GasCylinderFill::ReleaseBlockedError) { svc.release_fill!("F-OF-1") }

    drained = svc.drain_excess!("F-OF-1")
    assert_equal :corrected, drained.status
    assert_equal 0.639, drained.drained_kg
    assert_equal 14.561, drained.net_kg

    released = svc.release_fill!("F-OF-1")
    assert_equal :released, released.status
  end

  def test_normal_fill_within_limit_goes_straight_to_release
    cyl = lpg_cylinder(code: "T-OF-2")
    svc = service_for(cyl)
    req = lpg_request(code: "T-OF-2")
    record = svc.fill!(req, net_weight_kg: 14.0, id: "F-OF-2")
    assert_equal :ok, record.status
    assert_equal :released, svc.release_fill!("F-OF-2").status
  end

  def test_partial_drain_keeps_overfilled_until_below_limit
    cyl = lpg_cylinder(code: "T-OF-3")
    svc = service_for(cyl)
    req = lpg_request(code: "T-OF-3") # 25℃ 上限14.91
    record = svc.fill!(req, net_weight_kg: 15.91, id: "F-OF-3")
    assert record.overfilled? # 超1.0kg

    svc.drain_excess!("F-OF-3", 0.3)
    assert_equal :overfilled, record.status
    assert_in_delta 15.61, record.net_kg, 0.001

    svc.drain_excess!("F-OF-3") # 倒到上限
    assert_equal :corrected, record.status
    assert_operator record.net_kg, :<=, record.limit_kg + 0.005
    svc.release_fill!("F-OF-3")
    assert_equal :released, record.status
  end

  def test_drain_more_than_net_rejected
    cyl = lpg_cylinder(code: "T-OF-4")
    svc = service_for(cyl)
    svc.fill!(lpg_request(code: "T-OF-4"), net_weight_kg: 15.0, id: "F-OF-4")
    assert_raises(GasCylinderFill::OverfillCorrectionError) do
      svc.drain_excess!("F-OF-4", 99.0)
    end
  end

  def test_reweigh_after_drain_can_confirm_correction
    cyl = lpg_cylinder(code: "T-OF-5")
    svc = service_for(cyl)
    svc.fill!(lpg_request(code: "T-OF-5", ambient_temp_c: 40.0), gross_weight_kg: 31.7, id: "F-OF-5")
    # 先倒出0.8kg( net 14.4, 已低于上限)
    svc.drain_excess!("F-OF-5", 0.8)
    assert_equal :corrected, svc.station.ledger.fill("F-OF-5").status
    # 复检衡器重新称毛重: 皮重16.5 + 净重14.4 = 30.9, 仍在限内, 保持 corrected
    record = svc.weigh_fill!("F-OF-5", 30.9)
    assert_equal :corrected, record.status
    assert record.releasable?
    svc.release_fill!("F-OF-5")
    assert_equal :released, record.status
  end

  def test_drain_on_non_overfilled_record_rejected
    cyl = lpg_cylinder(code: "T-OF-6")
    svc = service_for(cyl)
    svc.fill!(lpg_request(code: "T-OF-6"), net_weight_kg: 14.0, id: "F-OF-6")
    assert_raises(GasCylinderFill::OverfillCorrectionError) { svc.drain_excess!("F-OF-6") }
  end
end
