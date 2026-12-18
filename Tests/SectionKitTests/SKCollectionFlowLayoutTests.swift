#if canImport(UIKit)
import SectionKit
import SectionUI
import Testing
import UIKit

private final class BoundsTrackingDelegate: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var queriedWidths: [CGFloat] = []
    var queriedHeights: [CGFloat] = []
    let scrollDirection: UICollectionView.ScrollDirection

    init(scrollDirection: UICollectionView.ScrollDirection) {
        self.scrollDirection = scrollDirection
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        1
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        queriedWidths.append(collectionView.bounds.width)
        queriedHeights.append(collectionView.bounds.height)
        switch scrollDirection {
        case .vertical:
            return CGSize(width: max(1, collectionView.bounds.width - 16), height: 56)
        case .horizontal:
            return CGSize(width: 120, height: max(1, collectionView.bounds.height - 16))
        @unknown default:
            return CGSize(width: 100, height: 56)
        }
    }
}

private final class FullWidthCell: UICollectionViewCell, SKLoadViewProtocol, SKConfigurableView {
    typealias Model = String

    func config(_ model: String) {}

    static func preferredSize(limit size: CGSize, model: String?) -> CGSize {
        CGSize(width: size.width, height: 56)
    }
}

@MainActor
@Suite("SKCollectionFlowLayout bounds invalidation", .serialized)
struct SKCollectionFlowLayoutTests {

    private func makeFixture(
        frame: CGRect,
        scrollDirection: UICollectionView.ScrollDirection
    ) -> (window: UIWindow, collectionView: UICollectionView, layout: SKCollectionFlowLayout, delegate: BoundsTrackingDelegate) {
        let layout = SKCollectionFlowLayout()
        layout.scrollDirection = scrollDirection
        layout.estimatedItemSize = .zero
        layout.sectionInset = UIEdgeInsets(top: 0, left: 8, bottom: 8, right: 8)

        let collectionView = UICollectionView(frame: frame, collectionViewLayout: layout)
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "cell")

        let delegate = BoundsTrackingDelegate(scrollDirection: scrollDirection)
        collectionView.dataSource = delegate
        collectionView.delegate = delegate

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        window.addSubview(collectionView)
        window.isHidden = false
        collectionView.layoutIfNeeded()
        return (window, collectionView, layout, delegate)
    }

    @Test("vertical cross-axis phased resize re-queries delegate metrics and updates item width")
    func verticalPhasedWidthChange() throws {
        let fixture = makeFixture(
            frame: CGRect(x: 0, y: 0, width: 867, height: 600),
            scrollDirection: .vertical
        )
        let indexPath = IndexPath(item: 0, section: 0)
        #expect(fixture.layout.layoutAttributesForItem(at: indexPath)?.size.width == 851)

        fixture.delegate.queriedWidths.removeAll()

        // Simulate landscape -> portrait phased safe-area transition: 867 -> 585 -> 669
        fixture.collectionView.bounds = CGRect(x: 0, y: 0, width: 585, height: 800)
        fixture.collectionView.layoutIfNeeded()
        #expect(fixture.layout.layoutAttributesForItem(at: indexPath)?.size.width == 569)

        fixture.collectionView.bounds = CGRect(x: 0, y: 0, width: 669, height: 800)
        fixture.collectionView.layoutIfNeeded()

        #expect(fixture.delegate.queriedWidths.contains(669))
        #expect(fixture.layout.layoutAttributesForItem(at: indexPath)?.size.width == 653)
    }

    @Test("horizontal cross-axis phased resize re-queries delegate metrics and updates item height")
    func horizontalPhasedHeightChange() throws {
        let fixture = makeFixture(
            frame: CGRect(x: 0, y: 0, width: 600, height: 400),
            scrollDirection: .horizontal
        )
        let indexPath = IndexPath(item: 0, section: 0)
        #expect(fixture.layout.layoutAttributesForItem(at: indexPath)?.size.height == 384)

        fixture.delegate.queriedHeights.removeAll()

        fixture.collectionView.bounds = CGRect(x: 0, y: 0, width: 600, height: 320)
        fixture.collectionView.layoutIfNeeded()
        #expect(fixture.layout.layoutAttributesForItem(at: indexPath)?.size.height == 304)

        fixture.collectionView.bounds = CGRect(x: 0, y: 0, width: 600, height: 480)
        fixture.collectionView.layoutIfNeeded()

        #expect(fixture.delegate.queriedHeights.contains(480))
        #expect(fixture.layout.layoutAttributesForItem(at: indexPath)?.size.height == 464)
    }

    @Test("vertical invalidation context sets delegate metrics only when width changes")
    func verticalInvalidationContextFlags() throws {
        let fixture = makeFixture(
            frame: CGRect(x: 0, y: 0, width: 669, height: 800),
            scrollDirection: .vertical
        )

        let scrollContext = try #require(
            fixture.layout.invalidationContext(forBoundsChange: CGRect(x: 0, y: 120, width: 669, height: 800))
                as? UICollectionViewFlowLayoutInvalidationContext
        )
        #expect(scrollContext.invalidateFlowLayoutDelegateMetrics == false)

        let heightOnlyContext = try #require(
            fixture.layout.invalidationContext(forBoundsChange: CGRect(x: 0, y: 0, width: 669, height: 600))
                as? UICollectionViewFlowLayoutInvalidationContext
        )
        #expect(heightOnlyContext.invalidateFlowLayoutDelegateMetrics == false)

        let widthChangeContext = try #require(
            fixture.layout.invalidationContext(forBoundsChange: CGRect(x: 0, y: 0, width: 585, height: 800))
                as? UICollectionViewFlowLayoutInvalidationContext
        )
        #expect(widthChangeContext.invalidateFlowLayoutDelegateMetrics == true)
        #expect(widthChangeContext.invalidateFlowLayoutAttributes == true)
    }

    @Test("horizontal invalidation context sets delegate metrics only when height changes")
    func horizontalInvalidationContextFlags() throws {
        let fixture = makeFixture(
            frame: CGRect(x: 0, y: 0, width: 600, height: 400),
            scrollDirection: .horizontal
        )

        let scrollContext = try #require(
            fixture.layout.invalidationContext(forBoundsChange: CGRect(x: 120, y: 0, width: 600, height: 400))
                as? UICollectionViewFlowLayoutInvalidationContext
        )
        #expect(scrollContext.invalidateFlowLayoutDelegateMetrics == false)

        let widthOnlyContext = try #require(
            fixture.layout.invalidationContext(forBoundsChange: CGRect(x: 0, y: 0, width: 720, height: 400))
                as? UICollectionViewFlowLayoutInvalidationContext
        )
        #expect(widthOnlyContext.invalidateFlowLayoutDelegateMetrics == false)

        let heightChangeContext = try #require(
            fixture.layout.invalidationContext(forBoundsChange: CGRect(x: 0, y: 0, width: 600, height: 480))
                as? UICollectionViewFlowLayoutInvalidationContext
        )
        #expect(heightChangeContext.invalidateFlowLayoutDelegateMetrics == true)
        #expect(heightChangeContext.invalidateFlowLayoutAttributes == true)
    }

    @Test("SKCollectionView section cell width recovers after phased bounds transition")
    func sectionCollectionViewPhasedResize() {
        let collectionView = SKCollectionView()
        collectionView.translatesAutoresizingMaskIntoConstraints = true
        collectionView.frame = CGRect(x: 0, y: 0, width: 867, height: 600)
        let section = FullWidthCell.wrapperToSingleTypeSection(["A"])
        section.sectionInset = UIEdgeInsets(top: 0, left: 8, bottom: 8, right: 8)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        window.addSubview(collectionView)
        window.isHidden = false

        collectionView.manager.reload(section)
        collectionView.layoutIfNeeded()

        let indexPath = IndexPath(item: 0, section: 0)
        #expect(collectionView.collectionViewLayout.layoutAttributesForItem(at: indexPath)?.size.width == 851)

        collectionView.bounds = CGRect(x: 0, y: 0, width: 585, height: 800)
        collectionView.layoutIfNeeded()
        #expect(collectionView.collectionViewLayout.layoutAttributesForItem(at: indexPath)?.size.width == 569)

        collectionView.bounds = CGRect(x: 0, y: 0, width: 669, height: 800)
        collectionView.layoutIfNeeded()
        #expect(collectionView.collectionViewLayout.layoutAttributesForItem(at: indexPath)?.size.width == 653)
    }
}
#endif
