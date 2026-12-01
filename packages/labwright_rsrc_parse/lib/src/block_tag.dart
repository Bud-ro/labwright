import 'dart:typed_data';

import 'blocks/BDHb_BDHc_BDHP_block_diagram.dart';
import 'blocks/BDTS_diagram_tag_store.dart';
import 'blocks/BKMK_bookmarks.dart';
import 'blocks/CCST_conditional_symbols.dart';
import 'blocks/CONP_CPC2_connector_pane.dart';
import 'blocks/CPST_CPSP_polymorphic_instance_names.dart';
import 'blocks/DFDS_default_data_space.dart';
import 'blocks/DSIM_data_space_image.dart';
import 'blocks/DTHP_data_type_heap.dart';
import 'blocks/FPHb_FPHc_FPHP_front_panel.dart';
import 'blocks/FPTD_front_panel_datalog_type.dart';
import 'blocks/FTAB_font_table.dart';
import 'blocks/LIBN_library_names.dart';
import 'blocks/LIvi_LIbd_LIfp_LIds_link_info.dart';
import 'blocks/LVSR_save_record.dart';
import 'blocks/MNGI_png_image.dart';
import 'blocks/PICT_picture.dart';
import 'blocks/TM80_type_map.dart';
import 'blocks/TRec_text_record.dart';
import 'blocks/VCTP_type_pool.dart';
import 'blocks/VICD_compiled_code.dart';
import 'blocks/VINS_embedded_vis.dart';
import 'blocks/VITS_tag_store.dart';
import 'blocks/WEMF_metafile.dart';
import 'blocks/icl8_icl4_ICON_icon.dart';
import 'blocks/vers_version.dart';
import 'byte_layout.dart';
import 'byte_record.dart';
import 'generated/block_views.dart';
import 'generated/catalogue.dart';
import 'pth0.dart';

export 'generated/catalogue.dart' show BlockTag;

Object? Function(Uint8List)? _decoderOf(BlockTag tag) => switch (tag) {
  BlockTag.fphb => decodeFrontPanel,
  BlockTag.bdhb => decodeBlockDiagram,
  BlockTag.vctp => ViTypePool.new,
  BlockTag.tm80 => ViTypeMap.new,
  BlockTag.dthp => ViDataTypeHeap.new,
  BlockTag.fptd => ViFrontPanelType.new,
  BlockTag.vicd => ViCompiledCode.new,
  BlockTag.dsim => ViDataSpaceImage.new,
  BlockTag.conp => ViConnectorPane.new,
  BlockTag.cpc2 => ViConnectorPane.new,
  BlockTag.icl8 => ViLegacyIcon.icl8,
  BlockTag.icl4 => ViLegacyIcon.icl4,
  BlockTag.icon => ViLegacyIcon.icon1,
  BlockTag.pict => ViPictPicture.new,
  BlockTag.mngi => ViPngStream.new,
  BlockTag.wemf => ViEmfMetafile.new,
  BlockTag.livi => ViLinkInfo.new,
  BlockTag.lifp => ViLinkInfo.new,
  BlockTag.libd => ViLinkInfo.new,
  BlockTag.lids => ViLinkInfo.new,
  BlockTag.libn => ViLibraryNames.new,
  BlockTag.vins => decodeEmbeddedVi,
  BlockTag.hlpp => ViPath.new,
  BlockTag.dllp => ViPath.new,
  BlockTag.lvsr => ViSaveRecord.new,
  BlockTag.vers => ViVersBlock.new,
  BlockTag.ftab => ViFontTable.new,
  BlockTag.vits => ViTagStore.new,
  BlockTag.bdts => ViDiagramTagStore.new,
  BlockTag.trec => ViTextRecord.new,
  BlockTag.ccst => ViConditionalSymbols.new,
  BlockTag.bkmk => ViBookmarkList.new,
  BlockTag.cpst => ViPolymorphicNames.new,
  BlockTag.cpsp => ViPolymorphicNames.new,
  _ => declaredDecoderOf(tag),
};

ByteLayout? _layoutOf(BlockTag tag) => switch (tag) {
  BlockTag.fphb => Fphb.layout,
  BlockTag.bdhb => Bdhb.layout,
  BlockTag.vctp => ViTypePool.layout,
  BlockTag.tm80 => ViTypeMapIndexed.layout,
  BlockTag.dthp => ViDataTypeHeapCompact.layout,
  BlockTag.fptd => ViFrontPanelTypeIndex.layout,
  BlockTag.vicd => ViCompiledCode.layout,
  BlockTag.dfds => ViDataSpace.layout,
  BlockTag.dsim => ViDataSpaceImage.layout,
  BlockTag.conp => ViConnectorPaneIndex.layout,
  BlockTag.cpc2 => ViConnectorPaneIndex.layout,
  BlockTag.icl8 => ViLegacyIcon.icl8Layout,
  BlockTag.icl4 => ViLegacyIcon.icl4Layout,
  BlockTag.icon => ViLegacyIcon.iconLayout,
  BlockTag.pict => ViPictPicture.layout,
  BlockTag.mngi => ViPngStream.layout,
  BlockTag.wemf => ViEmfMetafile.layout,
  BlockTag.livi => ViLinkInfo.layout,
  BlockTag.lifp => ViLinkInfo.layout,
  BlockTag.libd => ViLinkInfo.layout,
  BlockTag.lids => ViLinkInfo.layout,
  BlockTag.libn => ViLibraryNames.layout,
  BlockTag.vins => Vins.layout,
  BlockTag.hlpp => ViPath.layout,
  BlockTag.dllp => ViPath.layout,
  BlockTag.lvsr => ViSaveRecord.layout,
  BlockTag.vers => ViVersBlock.layout,
  BlockTag.ftab => ViFontTable.layout,
  BlockTag.vits => ViTagStore.layout,
  BlockTag.bdts => ViDiagramTagStore.layout,
  BlockTag.trec => ViTextRecord.layout,
  BlockTag.ccst => ViConditionalSymbols.layout,
  BlockTag.bkmk => ViBookmarkList.layout,
  BlockTag.cpst => ViPolymorphicNames.layout,
  BlockTag.cpsp => ViPolymorphicNames.layout,
  _ => declaredLayoutOf(tag),
};

/// The payload decoder and byte layout of each [BlockTag].
extension BlockTagDecoder on BlockTag {
  static final List<Object? Function(Uint8List)?> _decoders = [for (final tag in BlockTag.values) _decoderOf(tag)];
  static final List<ByteLayout?> _layouts = [for (final tag in BlockTag.values) _layoutOf(tag)];

  /// Decodes one section payload; null while the layout is not decoded, and for [BlockTag.dfds],
  /// which needs sibling blocks.
  Object? Function(Uint8List)? get decode => _decoders[index];

  /// The payload's byte layout, rendered into the block file's doc comment by
  /// `tool/gen_block_docs.dart`; null while the layout is not decoded.
  ByteLayout? get layout => _layouts[index];

  /// Whether the payload has a model: a [decode] function, or for [BlockTag.dfds] the
  /// context-taking `ViDataSpace.new`.
  bool get isDecoded => decode != null || this == BlockTag.dfds;

  /// Whether [decode] yields a [ByteRecord], so the payload can be re-emitted through the model.
  bool get hasWriter => decode is ByteRecord Function(Uint8List);

  /// Decodes [payload] when the tag [hasWriter], else null.
  ByteRecord? decodeRecord(Uint8List payload) => switch (decode) {
    final ByteRecord Function(Uint8List) decode => decode(payload),
    _ => null,
  };
}
