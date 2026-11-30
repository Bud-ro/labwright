import 'dart:typed_data';

import 'blocks/BDHb_BDHc_BDHP_block_diagram.dart';
import 'blocks/BDPW_password.dart';
import 'blocks/BDTS_diagram_tag_store.dart';
import 'blocks/BFAL_align_table.dart';
import 'blocks/BKMK_bookmarks.dart';
import 'blocks/CCST_conditional_symbols.dart';
import 'blocks/CNST_LPIN_node_uid_sets.dart';
import 'blocks/CONP_CPC2_connector_pane.dart';
import 'blocks/COUT_record.dart';
import 'blocks/CPD2_connector_pane_data.dart';
import 'blocks/CPMp_connector_pane_map.dart';
import 'blocks/CPST_CPSP_polymorphic_instance_names.dart';
import 'blocks/DFDS_default_data_space.dart';
import 'blocks/DLDR_record.dart';
import 'blocks/DSIM_data_space_image.dart';
import 'blocks/DTHP_data_type_heap.dart';
import 'blocks/FPEx_BDEx_link_entry_words.dart';
import 'blocks/FPHb_FPHc_FPHP_front_panel.dart';
import 'blocks/FPSE_BDSE_section_entry.dart';
import 'blocks/FPTD_front_panel_datalog_type.dart';
import 'blocks/FTAB_font_table.dart';
import 'blocks/GCDI_generated_code_debug_info.dart';
import 'blocks/GCPR_VPDP_constant_record.dart';
import 'blocks/HIST_history.dart';
import 'blocks/IPSR_offset_table.dart';
import 'blocks/LIBN_library_names.dart';
import 'blocks/LIvi_LIbd_LIfp_LIds_link_info.dart';
import 'blocks/LVSR_save_record.dart';
import 'blocks/MNGI_png_image.dart';
import 'blocks/MUID_max_uid.dart';
import 'blocks/NUID_SUID_BNID_id_table.dart';
import 'blocks/PICC_records.dart';
import 'blocks/PICT_picture.dart';
import 'blocks/PRT_print_settings.dart';
import 'blocks/RTSG_OBSG_CCSG_signature.dart';
import 'blocks/SCSR_source_signature.dart';
import 'blocks/STRG_HLPT_string_block.dart';
import 'blocks/TITL_title.dart';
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
  BlockTag.cpmp => ViConnectorPaneMap.new,
  BlockTag.cpd2 => ViConnectorPaneData.new,
  BlockTag.icl8 => ViLegacyIcon.icl8,
  BlockTag.icl4 => ViLegacyIcon.icl4,
  BlockTag.icon => ViLegacyIcon.icon1,
  BlockTag.picc => ViPiccRecord.new,
  BlockTag.pict => ViPictPicture.new,
  BlockTag.mngi => ViPngStream.new,
  BlockTag.wemf => ViEmfMetafile.new,
  BlockTag.livi => ViLinkInfo.new,
  BlockTag.lifp => ViLinkInfo.new,
  BlockTag.libd => ViLinkInfo.new,
  BlockTag.lids => ViLinkInfo.new,
  BlockTag.lpin => ViNodeUidSet.new,
  BlockTag.libn => ViLibraryNames.new,
  BlockTag.vins => decodeEmbeddedVi,
  BlockTag.strg => ViStringBlock.new,
  BlockTag.titl => ViTitle.new,
  BlockTag.hlpt => ViStringBlock.new,
  BlockTag.hlpp => ViPath.new,
  BlockTag.dllp => ViPath.new,
  BlockTag.lvsr => ViSaveRecord.new,
  BlockTag.vers => ViVersBlock.new,
  BlockTag.bdpw => ViPasswordRecord.new,
  BlockTag.ftab => ViFontTable.new,
  BlockTag.vits => ViTagStore.new,
  BlockTag.hist => ViHistory.new,
  BlockTag.muid => ViMaxUid.new,
  BlockTag.nuid => ViIdTable.new,
  BlockTag.suid => ViUidValueTable.new,
  BlockTag.bnid => ViUidValueTable.new,
  BlockTag.rtsg => ViSignature.new,
  BlockTag.obsg => ViSignature.new,
  BlockTag.ccsg => ViSignature.new,
  BlockTag.scsr => ViSourceSignature.new,
  BlockTag.gcpr => ViConstantRecord.gcpr,
  BlockTag.gcdi => ViGcdiRecord.new,
  BlockTag.fpse => ViSectionEntry.new,
  BlockTag.bdse => ViSectionEntry.new,
  BlockTag.fpex => ViLinkEntryWords.new,
  BlockTag.bdex => ViLinkEntryWords.new,
  BlockTag.bdts => ViDiagramTagStore.new,
  BlockTag.vpdp => ViConstantRecord.vpdp,
  BlockTag.prt => ViPrintRecord.new,
  BlockTag.dldr => ViDldrRecord.new,
  BlockTag.trec => ViTextRecord.new,
  BlockTag.ccst => ViConditionalSymbols.new,
  BlockTag.bfal => ViAlignTable.new,
  BlockTag.bkmk => ViBookmarkList.new,
  BlockTag.cnst => ViNodeUidSet.new,
  BlockTag.ipsr => ViOffsetTable.new,
  BlockTag.cpst => ViPolymorphicNames.new,
  BlockTag.cpsp => ViPolymorphicNames.new,
  BlockTag.cout => ViCoutRecord.new,
  _ => null,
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
  BlockTag.cpmp => ViConnectorPaneMap.layout,
  BlockTag.cpd2 => ViConnectorPaneData.layout,
  BlockTag.icl8 => ViLegacyIcon.icl8Layout,
  BlockTag.icl4 => ViLegacyIcon.icl4Layout,
  BlockTag.icon => ViLegacyIcon.iconLayout,
  BlockTag.picc => ViPiccRecord.layout,
  BlockTag.pict => ViPictPicture.layout,
  BlockTag.mngi => ViPngStream.layout,
  BlockTag.wemf => ViEmfMetafile.layout,
  BlockTag.livi => ViLinkInfo.layout,
  BlockTag.lifp => ViLinkInfo.layout,
  BlockTag.libd => ViLinkInfo.layout,
  BlockTag.lids => ViLinkInfo.layout,
  BlockTag.lpin => ViNodeUidSet.layout,
  BlockTag.libn => ViLibraryNames.layout,
  BlockTag.vins => Vins.layout,
  BlockTag.strg => ViStringBlock.layout,
  BlockTag.titl => ViTitle.layout,
  BlockTag.hlpt => ViStringBlock.layout,
  BlockTag.hlpp => ViPath.layout,
  BlockTag.dllp => ViPath.layout,
  BlockTag.lvsr => ViSaveRecord.layout,
  BlockTag.vers => ViVersBlock.layout,
  BlockTag.bdpw => ViPasswordRecord.layout,
  BlockTag.ftab => ViFontTable.layout,
  BlockTag.vits => ViTagStore.layout,
  BlockTag.hist => ViHistory.layout,
  BlockTag.muid => ViMaxUid.layout,
  BlockTag.nuid => ViIdTable.layout,
  BlockTag.suid => ViUidValueTable.layout,
  BlockTag.bnid => ViUidValueTable.layout,
  BlockTag.rtsg => ViSignature.layout,
  BlockTag.obsg => ViSignature.layout,
  BlockTag.ccsg => ViSignature.layout,
  BlockTag.scsr => ViSourceSignature.layout,
  BlockTag.gcpr => ViConstantRecord.gcprLayout,
  BlockTag.gcdi => ViGcdiRecord.layout,
  BlockTag.fpse => ViSectionEntry.layout,
  BlockTag.bdse => ViSectionEntry.layout,
  BlockTag.fpex => ViLinkEntryWords.layout,
  BlockTag.bdex => ViLinkEntryWords.layout,
  BlockTag.bdts => ViDiagramTagStore.layout,
  BlockTag.vpdp => ViConstantRecord.vpdpLayout,
  BlockTag.prt => ViPrintRecord.layout,
  BlockTag.dldr => ViDldrRecord.layout,
  BlockTag.trec => ViTextRecord.layout,
  BlockTag.ccst => ViConditionalSymbols.layout,
  BlockTag.bfal => ViAlignTable.layout,
  BlockTag.bkmk => ViBookmarkList.layout,
  BlockTag.cnst => ViNodeUidSet.layout,
  BlockTag.ipsr => ViOffsetTable.layout,
  BlockTag.cpst => ViPolymorphicNames.layout,
  BlockTag.cpsp => ViPolymorphicNames.layout,
  BlockTag.cout => ViCoutRecord.layout,
  _ => null,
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
