with Lw.Types;
with Lw.Rules;      use Lw.Rules;
with Lw.Heap_Ids;   use Lw.Heap_Ids;
with Lw.Links;      use Lw.Links;
with Lw.Data_Space; use Lw.Data_Space;
with Lw.Primitive_Offsets;

package body Lw.Catalogue is

   type Basis is (Corpus_Label, Adjacency, Review, No_Basis);

   No_Rule_Table : constant U16 := U16'Last;

   Ellipsis : constant String := Character'Val (16#E2#) & Character'Val (16#80#) & Character'Val (16#A6#);

   function Fourcc (S : String) return U32 is
      V : U32 := 0;
   begin
      for C of S loop
         V := V * U8_Modulus + Character'Pos (C);
      end loop;
      return V;
   end Fourcc;

   function Standing_Of (B : Basis) return Standing is
     (case B is
        when Corpus_Label       => Confirmed,
        when Adjacency | Review => Inferred,
        when No_Basis           => Unnamed);

   procedure Fill
     (Tags : in out All_Tags; Classes : in out All_Classes; Attributes : in out All_Attributes;
      Type_Codes : in out All_Type_Codes; Link_Kinds : in out All_Link_Kinds;
      Refnum_Kinds, Measure_Flavours : in out All_Named_Codes; Primitives : in out All_Primitives;
      Terminals : in out All_Terminals; Rules : in out All_Rules; Enums : in out All_Enums; Pool : in out All_Bytes;
      Caps : All_Words; Counts : in out All_Words)
   is
      Count : array (Catalogue_Table) of Length := [others => 0];
      Used  : Length;

      type Rule_Texts is array (Rule) of Span;

      Rule_Names : Rule_Texts := [others => Empty];
      Rule_Docs  : Rule_Texts := [others => Empty];
      Fault_Type : Span;
      Slot_Type  : Span;
      Flag_Type  : Span;

      procedure Text (S : String; Into : out Span) with
        Post => Used >= Used'Old
      is
      begin
         Into := (First => U32 (Used), Len => 0);
         if Big (S'Length) > Length'Last - Used then
            return;
         end if;
         for K in 0 .. Big (S'Length) - 1 loop
            if Used + K < Big (Caps (Pool_Slot)) then
               Pool (Used + K) := Character'Pos (S (S'First + Natural (K)));
            end if;
         end loop;
         Into.Len := U32 (S'Length);
         Used := Used + Big (S'Length);
      end Text;

      function Room (T : Catalogue_Table) return Boolean is (Count (T) < Big (Caps (Slot (T))));

      procedure Counted (T : Catalogue_Table) with
        Post => Count (T) >= Count'Old (T)
      is
      begin
         if Count (T) < Length'Last then
            Count (T) := Count (T) + 1;
         end if;
      end Counted;

      procedure Tag (Code : String; Body_Table : Table_Id; Doc : String) with
        Post => Used >= Used'Old
      is
         Row : Tag_Row :=
           (Tag => Fourcc (Code), Body_Table => Lw.Rows.Code (Body_Table), Reserved => 0, others => Empty);
      begin
         Text (Code, Row.Name);
         Text (Doc, Row.Doc);
         if Room (T_Tag) then
            Tags (Count (T_Tag)) := Row;
         end if;
         Counted (T_Tag);
      end Tag;

      procedure Class (Code : U16; Heap : Heap_Kind; Role : Heap_Ids.Role; S : Standing; Name, Key : String) with
        Post => Used >= Used'Old
      is
         Row : Class_Row :=
           (Code => Code, Heap => U16 (Heap_Kind'Pos (Heap)), Role => U16 (Heap_Ids.Role'Pos (Role)),
            Standing => U16 (Standing'Pos (S)), others => Empty);
      begin
         Text (Name, Row.Name);
         Text (Key, Row.Key);
         if Room (T_Class) then
            Classes (Count (T_Class)) := Row;
         end if;
         Counted (T_Class);
      end Class;

      procedure Attribute (Space : Id_Space; Id : U16; Value : Value_Kind; S : Standing; Name : String) with
        Post => Used >= Used'Old
      is
         Row : Attribute_Row :=
           (Id => Id, Space => U16 (Id_Space'Pos (Space)), Value => U16 (Value_Kind'Pos (Value)),
            Standing => U16 (Standing'Pos (S)), Name => Empty);
      begin
         Text (Name, Row.Name);
         if Room (T_Attribute) then
            Attributes (Count (T_Attribute)) := Row;
         end if;
         Counted (T_Attribute);
      end Attribute;

      procedure Type_Code (Name : String; Code : U8; F : Family) with
        Post => Used >= Used'Old
      is
         Row : Type_Code_Row :=
           (Code => Code, Shape => Lw.Types.Code (Lw.Types.Shape_Of (Code)), Standing => U16 (Standing'Pos (Inferred)),
            Family => U32 (Family'Pos (F)), Name => Empty);
      begin
         Text (Name, Row.Name);
         if Room (T_Type_Code) then
            Type_Codes (Count (T_Type_Code)) := Row;
         end if;
         Counted (T_Type_Code);
      end Type_Code;

      procedure Link_Kind (Kind : String; S : Standing) with
        Post => Used >= Used'Old
      is
         Row : Link_Kind_Row := (Kind => Fourcc (Kind), Standing => U32 (Standing'Pos (S)), Name => Empty);
      begin
         Text (Kind, Row.Name);
         if Room (T_Link_Kind) then
            Link_Kinds (Count (T_Link_Kind)) := Row;
         end if;
         Counted (T_Link_Kind);
      end Link_Kind;

      procedure Refnum_Kind (Code : U32; Name : String) with
        Post => Used >= Used'Old
      is
         Row : Named_Code_Row := (Code => Code, Standing => U32 (Standing'Pos (Inferred)), Name => Empty);
      begin
         Text (Name, Row.Name);
         if Room (T_Refnum_Kind) then
            Refnum_Kinds (Count (T_Refnum_Kind)) := Row;
         end if;
         Counted (T_Refnum_Kind);
      end Refnum_Kind;

      procedure Measure_Flavour (Code : U32; Name : String) with
        Post => Used >= Used'Old
      is
         Row : Named_Code_Row := (Code => Code, Standing => U32 (Standing'Pos (Inferred)), Name => Empty);
      begin
         Text (Name, Row.Name);
         if Room (T_Measure_Flavour) then
            Measure_Flavours (Count (T_Measure_Flavour)) := Row;
         end if;
         Counted (T_Measure_Flavour);
      end Measure_Flavour;

      procedure Primitive (Id : U32; B : Basis; Name : String) with
        Post => Used >= Used'Old
      is
         Row : Primitive_Row := (Id => Id, Standing => U32 (Standing'Pos (Standing_Of (B))), others => Empty);
      begin
         Text (Name, Row.Name);
         case B is
            when Corpus_Label => Text ("a label the corpus attaches to nodes with the id", Row.Basis);
            when Adjacency =>
               Text ("the position of the id among neighbouring ids whose names are known", Row.Basis);
            when Review       => Text ("an icon review", Row.Basis);
            when No_Basis     => Text ("", Row.Basis);
         end case;
         if Room (T_Primitive) then
            Primitives (Count (T_Primitive)) := Row;
         end if;
         Counted (T_Primitive);
      end Primitive;

      procedure Terminal (P : Lw.Primitive_Offsets.Terminal_Offset) with
        Post => Used = Used'Old
      is
      begin
         if Room (T_Primitive_Terminal) then
            Terminals (Count (T_Primitive_Terminal)) :=
              (Id => U32 (abs P.Key), Terminal => P.Terminal, By_Class => (if P.Key < 0 then 1 else 0),
               Width => I16 (P.Width), Height => I16 (P.Height), Dx => I16 (P.Dx), Dy => I16 (P.Dy));
         end if;
         Counted (T_Primitive_Terminal);
      end Terminal;

      procedure Rule_Info (R : Rule; Name : String; Table : U16; Doc : String) with
        Post => Used >= Used'Old
      is
      begin
         Text (Name, Rule_Names (R));
         Text (Doc, Rule_Docs (R));
         if Room (T_Rule) then
            Rules (Count (T_Rule)) :=
              (Rule => Lw.Rules.Code (R), Table => Table, Reserved => 0, Name => Rule_Names (R), Doc => Rule_Docs (R));
         end if;
         Counted (T_Rule);
      end Rule_Info;

      procedure Rule_Info (R : Rule; Name : String; Table : Table_Id; Doc : String) with
        Post => Used >= Used'Old
      is
      begin
         Rule_Info (R, Name, Lw.Rows.Code (Table), Doc);
      end Rule_Info;

      procedure Rule_Info (R : Rule; Name : String; Doc : String) with
        Post => Used >= Used'Old
      is
      begin
         Rule_Info (R, Name, No_Rule_Table, Doc);
      end Rule_Info;

      procedure Enum (Type_Of : Span; Name : Span; Doc : Span; Value : U32; Is_Flag : Boolean) with
        Post => Used = Used'Old
      is
      begin
         if Room (T_Enum_Value) then
            Enums (Count (T_Enum_Value)) :=
              (Type_Of => Type_Of, Name => Name, Doc => Doc, Value => Value, Is_Flag => (if Is_Flag then 1 else 0));
         end if;
         Counted (T_Enum_Value);
      end Enum;

      procedure Rule_Values is
         Type_Of : Span;
      begin
         Text ("lw_rule", Type_Of);
         for R in Rule loop
            Enum (Type_Of, Rule_Names (R), Rule_Docs (R), U32 (Rule'Pos (R)), False);
         end loop;
      end Rule_Values;

      procedure Fault (F : Fault_Reason; Name : String) with
        Post => Used >= Used'Old
      is
         Named : Span;
      begin
         Text (Name, Named);
         Enum (Fault_Type, Named, Empty, Lw.Rules.Code (F), False);
      end Fault;

      procedure Link_Slot (S : Lw.Links.Slot; Name : String) with
        Post => Used >= Used'Old
      is
         Named : Span;
      begin
         Text (Name, Named);
         Enum (Slot_Type, Named, Empty, U32 (Lw.Links.Slot'Pos (S)), False);
      end Link_Slot;

      procedure Map_Flag (F : Lw.Data_Space.Map_Flag; Name : String) with
        Post => Used >= Used'Old
      is
         Named : Span;
      begin
         Text (Name, Named);
         Enum (Flag_Type, Named, Empty, Lw.Data_Space.Map_Flag_Bit (F), True);
      end Map_Flag;

   begin
      Used := Big (Counts (Pool_Slot));
      Tag ("ADir", T_Directory, "Library directory: per member, its section id, kind, version and name");
      Tag ("BDEx", T_Number_Block, "One zero word per block-diagram link entry");
      Tag ("BDHP", T_Opaque, "Block-diagram heap in the P encoding");
      Tag ("BDHT", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("BDHX", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("BDHb", T_Heap, "Block-diagram object heap, a C4 record heap");
      Tag ("BDHc", T_C_Heap, "Block-diagram heap in the c encoding");
      Tag ("BDPW", T_Digest, "Block-diagram password");
      Tag ("BDSE", T_Number_Block, "Block-diagram section entry");
      Tag ("BDTS", T_Tag_Store, "Block-diagram TS as a grid of u32 words");
      Tag ("BFAL", T_Number_Block, "Align table");
      Tag ("BKMK", T_Text_Block, "Bookmarks");
      Tag ("BNID", T_Number_Block, "(uid, value) pairs over block-diagram wires");
      Tag ("CCSG", T_Digest, "Compiled-code signature, a 16-byte digest that signs the compiler build, not the VI");
      Tag ("CCST", T_Text_Block, "Conditional-compilation symbols and their values at save time");
      Tag ("CGRS", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("CNST", T_Number_Block, "Ids of the constant-folded objects");
      Tag ("CONP", T_Type_Ref, "The connector pane's function type");
      Tag ("COUT", T_Number_Block, "Three u32 words");
      Tag ("CPC2", T_Type_Ref, "A second function type with the same terminals as conp, in the same forms");
      Tag ("CPCT", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("CPD2", T_Type_Ref, "The cpc2 index again");
      Tag ("CPDI", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("CPMp", T_Number_Block, "Connector pane map");
      Tag ("CPRF", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("CPSP", T_Text_Block, "Polymorphic VI instance selector names, one Pascal string per instance");
      Tag ("CPST", T_Text_Block, "Polymorphic VI instance menu names, one Pascal string per instance");
      Tag ("CPTM", T_Opaque, "The LabVIEW 7 predecessor of conp");
      Tag ("CURS", T_Opaque, "Mac cursor resource");
      Tag ("DFDS", T_Data_Space, "Default data space");
      Tag ("DLDR", T_Number_Block,
           "Seven pointer-sized slots of an in-memory structure, in standard VIs that carry dfds");
      Tag ("DLG3", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("DLGH", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("DLLP", T_Text_Block, "Path of a linked DLL (PTH0)");
      Tag ("DNm#", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("DSIM", T_Image, "Data-space image");
      Tag ("DSTM", T_Opaque, "Predecessor of tm80 whose type descriptors are stored inline");
      Tag ("DTHP", T_Heap_Types, "Locates the heap type-descriptor index range within the vctp top-level list");
      Tag ("ERRH", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("FDFL", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("FLAG", T_Number_Block, "LabVIEW 4.0 and older");
      Tag ("FPEx", T_Number_Block, "One zero word per front-panel link entry");
      Tag ("FPHP", T_Opaque, "Front-panel heap in the P encoding");
      Tag ("FPHT", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("FPHX", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("FPHb", T_Heap, "Front-panel object heap, a C4 record heap");
      Tag ("FPHc", T_C_Heap, "Front-panel heap in the c encoding");
      Tag ("FPRT", T_Number_Block, "Six u16 values: 0x0800, 0 and a rectangle, top, left, bottom and right; in the facade VIs of XControls");
      Tag ("FPSE", T_Number_Block, "Front-panel section entry");
      Tag ("FPTD", T_Type_Ref, "The front panel's datalog record type");
      Tag ("FPTS", T_Tag_Store, "Front-panel tag store: per object, an oid and its tags");
      Tag ("FTAB", T_Font_Table, "Font table");
      Tag ("GCDI", T_Number_Block, "Generated-code debug info");
      Tag ("GCPR", T_Number_Block, "Generated-code property record");
      Tag ("GTMI", T_Number_Block, "Big-endian u32 values: a count and that many pairs, the first of each pair rising");
      Tag ("HBIN", T_Number_Block, "Big-endian u32 values: 1, a count and that many entries of five values; beside HBUF");
      Tag ("HBUF", T_Text_Block, "A list of texts, each a u32 length and its bytes, to the end of the section");
      Tag ("HDb#", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("HIST", T_History, "Revision history record");
      Tag ("HLPP", T_Text_Block, "Context-help document path (PTH0)");
      Tag ("HLPT", T_Text_Block, "The help tag, the topic key into the help file hlpp names, in the strg layout");
      Tag ("HLPU", T_Number_Block, "Help-related");
      Tag ("HLPW", T_Text_Block, "Help-related");
      Tag ("HLPX", T_Number_Block, "Help-related");
      Tag ("ICN#", T_Opaque, "Mac icon-list resource");
      Tag ("ICON", T_Icon, "32x32 icon at 1 bit per pixel in the Mac ICON layout");
      Tag ("IPSR", T_Number_Block, "Strictly rising byte offsets into the compiled code");
      Tag ("LIBN", T_Text_Block, "Names of the libraries owning the VI");
      Tag ("LIbd", T_Link_List, "Link info for the block diagram");
      Tag ("LIds", T_Link_List, "Link info for the data space");
      Tag ("LIfp", T_Link_List, "Link info for the front panel");
      Tag ("LIvi", T_Link_List, "Link info for the VI");
      Tag ("LPIN", T_Number_Block, "Ids of the loop-invariant objects");
      Tag ("LPTH", T_Text_Block, "Listed by the LabVIEW wiki");
      Tag ("LST#", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("LVIN", T_Opaque, "LabVIEW 4.0 and older");
      Tag ("LVSR", T_Save_Record, "LabVIEW save record");
      Tag ("LVzp", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("MItm", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("MNGI", T_Picture, "A picture as a PNG stream, or occasionally an MNG stream");
      Tag ("MUID", T_Number_Block, "The largest object id over the front-panel and block-diagram heaps");
      Tag ("NODH", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("NOEG", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("NUID", T_Number_Block, "Block-diagram object ids, a zero and a wire first");
      Tag ("OBSG", T_Digest, "Object signature, a 16-byte digest");
      Tag ("OMId", T_Opaque, "Not decoded");
      Tag ("PATH", T_Text_Block, "A PTH0 path, in the menu files of a palette");
      Tag ("PICC", T_Number_Block, "Twelve-byte records of a kind, flags and a rectangle inside the panels");
      Tag ("PICT", T_Opaque, "QuickDraw PICT v2 picture");
      Tag ("PNGI", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("PRT ", T_Print, "Print settings record");
      Tag ("RSID", T_Opaque, "Not decoded");
      Tag ("RTMP", T_Text_Block, "A PTH0 path; in the corpus, to a run-time menu file (.rtm)");
      Tag ("RTSG", T_Digest, "Run-time signature, a 16-byte digest");
      Tag ("SCSR", T_Digest, "Source signature");
      Tag ("STR ", T_Variant, "A flattened variant; in a VI library, one Pascal string read as a text block");
      Tag ("STR#", T_Text_Block, "Mac string-list resource: a u16 count and that many Pascal strings");
      Tag ("STRG", T_Text_Block, "VI description text");
      Tag ("SUID", T_Number_Block, "(uid, value) pairs over block-diagram terminals");
      Tag ("TITL", T_Text_Block, "The custom front-panel window title, a Pascal string");
      Tag ("TM80", T_Type_Map, "Data-space type map (LabVIEW 8.0 and later)");
      Tag ("TRec", T_Text_Record, "Text record");
      Tag ("UCRF", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("VCTP", T_Type_Pool, "Type-descriptor pool");
      Tag ("VICD", T_Code,
           "Compiled code for one target architecture: regions of machine code and data, a fixup table and a trailer");
      Tag ("VIMS", T_Number_Block,
           "Big-endian u16 values: 0xffff, 0, a count and that many pairs, one value of each pair 0xffff");
      Tag ("VINS", T_Opaque, "The instance VIs of Express VIs");
      Tag ("VITS", T_Tag_Store, "VI tag store");
      Tag ("VPDP", T_Number_Block, "VI property data record");
      Tag ("WEMF", T_Metafile, "Windows enhanced metafile");
      Tag ("ZCRF", T_Opaque, "Listed by the LabVIEW wiki");
      Tag ("icl4", T_Icon, "32x32 icon at 4 bits per pixel in the Mac icl4 layout");
      Tag ("icl8", T_Icon, "32x32 icon at 8 bits per pixel in the Mac icl8 layout");
      Tag ("ics#", T_Opaque, "Mac small icon-list resource");
      Tag ("ics4", T_Opaque, "Mac small icon resource");
      Tag ("ics8", T_Opaque, "Mac small icon resource");
      Tag ("vers", T_Version, "Version record in the Mac vers layout");
      Class (16#0009#, Diagram, Decoration_Role, Inferred, "Chrome", "chrome");
      Class (16#000A#, Diagram, Terminal_Role, Confirmed, "Label", "text_label");
      Class (16#000B#, Diagram, Terminal_Role, Inferred, "Control part", "control_part");
      Class (16#000C#, Diagram, Terminal_Cluster_Role, Confirmed, "Terminal cluster", "terminal_cluster");
      Class (16#000D#, Diagram, Terminal_Role, Confirmed, "Enum/ring item list", "item_list");
      Class (16#0013#, Diagram, Unknown_Role, Inferred, "Constant", "constant");
      Class (16#0014#, Diagram, Terminal_Role, Inferred, "Expression Node terminal", "expression_node_terminal");
      Class (16#0015#, Diagram, Terminal_Role, Inferred, "Terminal holder", "terminal_holder");
      Class (16#0016#, Diagram, Terminal_Role, Inferred, "Front-panel terminal", "panel_terminal");
      Class (16#0017#, Diagram, Wire_Role, Inferred, "Signal", "signal");
      Class (16#001B#, Diagram, Frame_Role, Inferred, "Structure frame", "frame");
      Class (16#001D#, Diagram, Wire_Role, Inferred, "Wire", "wire");
      Class (16#0020#, Diagram, Structure_Role, Inferred, "For Loop", "for_loop");
      Class (16#0021#, Diagram, Structure_Role, Inferred, "While Loop", "while_loop");
      Class (16#0022#, Diagram, Terminal_Role, Inferred, "Loop tunnel", "loop_tunnel");
      Class (16#0023#, Diagram, Terminal_Role, Inferred, "Tunnel indexer", "tunnel_indexer");
      Class (16#0024#, Diagram, Terminal_Role, Inferred, "Iteration terminal", "iteration_terminal");
      Class (16#0025#, Diagram, Terminal_Role, Inferred, "Conditional terminal", "conditional_terminal");
      Class (16#0026#, Diagram, Terminal_Role, Inferred, "Count terminal", "count_terminal");
      Class (16#0027#, Diagram, Terminal_Role, Inferred, "Left shift register", "left_shift_register");
      Class (16#0028#, Diagram, Terminal_Role, Inferred, "Right shift register", "right_shift_register");
      Class (16#0029#, Diagram, Structure_Role, Inferred, "Stacked Sequence structure", "stacked_sequence");
      Class (16#002A#, Diagram, Terminal_Role, Inferred, "Sequence tunnel", "sequence_tunnel");
      Class (16#002B#, Diagram, Terminal_Role, Inferred, "Sequence local", "sequence_local");
      Class (16#002C#, Diagram, Structure_Role, Inferred, "Case structure", "case_structure");
      Class (16#002D#, Diagram, Terminal_Role, Inferred, "Case tunnel", "case_tunnel");
      Class (16#002E#, Diagram, Terminal_Role, Inferred, "Case selector terminal", "case_selector_terminal");
      Class (16#002F#, Diagram, Node_Role, Inferred, "Primitive", "primitive");
      Class (16#0030#, Diagram, Terminal_Role, Inferred, "Primitive terminal", "primitive_terminal");
      Class (16#0031#, Diagram, Node_Role, Inferred, "Sub-VI call", "sub_vi_call");
      Class (16#0032#, Diagram, Node_Role, Inferred, "Static VI Reference", "static_vi_reference");
      Class (16#0033#, Diagram, Terminal_Role, Inferred, "Sub-VI call terminal", "sub_vi_terminal");
      Class (16#0034#, Diagram, Node_Role, Inferred, "Bundle", "bundle");
      Class (16#0035#, Diagram, Terminal_Role, Inferred, "Bundle terminal", "bundle_terminal");
      Class (16#0036#, Diagram, Node_Role, Inferred, "Unbundle", "unbundle");
      Class (16#0037#, Diagram, Terminal_Role, Inferred, "Unbundle terminal", "unbundle_terminal");
      Class (16#003A#, Diagram, Node_Role, Inferred, "Build Array", "build_array");
      Class (16#003B#, Diagram, Terminal_Role, Inferred, "Build Array terminal", "build_array_terminal");
      Class (16#003C#, Diagram, Node_Role, Inferred, "Index & Bundle Cluster Array", "index_bundle_cluster_array");
      Class (16#003D#, Diagram, Terminal_Role, Inferred, "Index & Bundle terminal",
             "index_bundle_cluster_array_terminal");
      Class (16#003E#, Diagram, Node_Role, Inferred, "Concatenate Strings", "concatenate_strings");
      Class (16#003F#, Diagram, Terminal_Role, Inferred, "Concatenate Strings terminal",
             "concatenate_strings_terminal");
      Class (16#0040#, Diagram, Node_Role, Inferred, "Decimate 1D Array", "decimate_array");
      Class (16#0041#, Diagram, Terminal_Role, Inferred, "Decimate 1D Array terminal", "decimate_array_terminal");
      Class (16#0042#, Diagram, Node_Role, Shape_Only, "Array node (0x0042)", "node0042");
      Class (16#0043#, Diagram, Terminal_Role, Shape_Only, "Array node (0x0042) terminal", "terminal0043");
      Class (16#0044#, Diagram, Node_Role, Inferred, "Index Array", "index_array");
      Class (16#0045#, Diagram, Terminal_Role, Inferred, "Index Array terminal", "index_array_terminal");
      Class (16#0048#, Diagram, Node_Role, Inferred, "Array Subset", "array_subset");
      Class (16#0049#, Diagram, Terminal_Role, Inferred, "Array Subset terminal", "array_subset_terminal");
      Class (16#004A#, Diagram, Node_Role, Inferred, "Formula Node", "formula_node");
      Class (16#004B#, Diagram, Terminal_Role, Inferred, "Formula Node terminal", "formula_node_terminal");
      Class (16#004E#, Diagram, Terminal_Role, Inferred,
             "Iconic constant (Empty String, Not A Path" & Ellipsis & ")", "icon_constant");
      Class (16#004F#, Diagram, Terminal_Role, Inferred, "Boolean", "boolean");
      Class (16#0050#, Diagram, Terminal_Role, Confirmed, "Numeric", "numeric");
      Class (16#0051#, Diagram, Terminal_Role, Inferred, "String", "string");
      Class (16#0052#, Diagram, Structure_Role, Inferred, "Array", "array");
      Class (16#0053#, Diagram, Structure_Role, Inferred, "Cluster", "cluster");
      Class (16#0055#, Diagram, Terminal_Role, Inferred, "Refnum (queue, event, DVR)", "refnum");
      Class (16#0056#, Diagram, Terminal_Role, Inferred, "Color box", "color_box");
      Class (16#0057#, Diagram, Terminal_Role, Confirmed, "Enum/ring", "enum_ring");
      Class (16#005B#, Diagram, Terminal_Role, Inferred, "Path", "path");
      Class (16#005F#, Diagram, Terminal_Role, Inferred, "Picture", "picture");
      Class (16#0062#, Diagram, Terminal_Role, Inferred, "Bundle/Unbundle By Name terminal", "by_name_terminal");
      Class (16#0063#, Diagram, Node_Role, Inferred, "Bundle/Unbundle By Name", "bundle_by_name");
      Class (16#0064#, Diagram, Structure_Role, Inferred, "Type definition instance", "type_definition");
      Class (16#0066#, Diagram, Node_Role, Inferred, "Convert Unit", "convert_unit");
      Class (16#0067#, Diagram, Terminal_Role, Inferred, "Static VI Reference terminal",
             "static_vi_reference_terminal");
      Class (16#0068#, Diagram, Terminal_Role, Confirmed, "Connector terminal", "connector_terminal");
      Class (16#006A#, Diagram, Node_Role, Confirmed, "Call Library Function Node", "call_library");
      Class (16#006B#, Diagram, Terminal_Role, Inferred, "Call Library parameter terminal", "call_library_terminal");
      Class (16#006C#, Diagram, Node_Role, Inferred, "Compound Arithmetic", "compound_arithmetic");
      Class (16#006D#, Diagram, Terminal_Role, Inferred, "Compound Arithmetic terminal",
             "compound_arithmetic_terminal");
      Class (16#007E#, Diagram, Structure_Role, Confirmed, "Diagram root", "root");
      Class (16#008C#, Diagram, Node_Role, Inferred, "Property Node", "property_node");
      Class (16#008D#, Diagram, Terminal_Role, Inferred, "Property terminal", "property_terminal");
      Class (16#008E#, Diagram, Terminal_Role, Inferred, "Reference and error terminal", "ref_error_terminal");
      Class (16#0090#, Diagram, Terminal_Role, Inferred, "Scan From String terminal", "scan_from_string_terminal");
      Class (16#0091#, Diagram, Terminal_Role, Inferred, "Format Into String terminal", "format_into_string_terminal");
      Class (16#0092#, Diagram, Node_Role, Inferred, "Scan From String", "scan_from_string");
      Class (16#0093#, Diagram, Node_Role, Inferred, "Format Into String", "format_into_string");
      Class (16#0094#, Diagram, Terminal_Role, Inferred, "I/O name (channel, tag)", "io_name");
      Class (16#0095#, Diagram, Terminal_Role, Inferred, "Case selector label", "case_selector_label");
      Class (16#00A9#, Diagram, Node_Role, Inferred, "Invoke Node", "invoke_node");
      Class (16#00AA#, Diagram, Terminal_Role, Inferred, "Invoke Node parameter terminal", "invoke_terminal");
      Class (16#00AE#, Diagram, Node_Role, Inferred, "Call By Reference / asynchronous call", "call_by_reference");
      Class (16#00B3#, Diagram, Terminal_Role, Inferred, "MATLAB script node terminal", "matlab_script_terminal");
      Class (16#00B4#, Diagram, Node_Role, Inferred, "MATLAB script node", "matlab_script_node");
      Class (16#00B5#, Diagram, Terminal_Role, Inferred, "Combo box", "combo_box");
      Class (16#00B6#, Diagram, Node_Role, Inferred, "Local variable", "local_variable");
      Class (16#00B7#, Diagram, Terminal_Role, Inferred, "Local variable terminal", "local_variable_terminal");
      Class (16#00B8#, Diagram, Terminal_Role, Inferred, "Waveform", "waveform");
      Class (16#00B9#, Diagram, Node_Role, Inferred, "Replace Array Subset", "replace_array_subset");
      Class (16#00BA#, Diagram, Terminal_Role, Inferred, "Replace Array Subset terminal",
             "replace_array_subset_terminal");
      Class (16#00BB#, Diagram, Node_Role, Inferred, "Insert Into Array", "insert_into_array");
      Class (16#00BC#, Diagram, Terminal_Role, Inferred, "Insert Into Array terminal", "insert_into_array_terminal");
      Class (16#00BD#, Diagram, Node_Role, Inferred, "Delete From Array", "delete_from_array");
      Class (16#00BE#, Diagram, Terminal_Role, Inferred, "Delete From Array terminal", "delete_from_array_terminal");
      Class (16#00C0#, Diagram, Node_Role, Inferred, "Expression Node", "expression_node");
      Class (16#00C1#, Diagram, Terminal_Role, Confirmed, "Tip strip", "tip_strip");
      Class (16#00C2#, Diagram, Terminal_Role, Inferred, "Variant", "variant");
      Class (16#00C5#, Diagram, Node_Role, Inferred, "Polymorphic VI call", "polymorphic_vi_call");
      Class (16#00C6#, Diagram, Terminal_Role, Inferred, "Polymorphic VI call terminal", "polymorphic_vi_terminal");
      Class (16#00CA#, Diagram, Structure_Role, Inferred, "Flat Sequence structure", "flat_sequence");
      Class (16#00CB#, Diagram, Terminal_Role, Inferred, "Sequence frame tunnel", "sequence_frame_tunnel");
      Class (16#00CC#, Diagram, Terminal_Role, Inferred, "Express VI call part", "express_vi_part");
      Class (16#00CD#, Diagram, Structure_Role, Inferred, "Disable structure", "disable_structure");
      Class (16#00CE#, Diagram, Terminal_Role, Inferred, "Disable structure tunnel", "disable_tunnel");
      Class (16#00D0#, Diagram, Node_Role, Inferred, "Waveform node", "waveform_node");
      Class (16#00D1#, Diagram, Terminal_Role, Inferred, "Waveform node terminal", "waveform_node_terminal");
      Class (16#00D2#, Diagram, Decoration_Role, Inferred, "Listbox/legend item", "list_item");
      Class (16#00D5#, Diagram, Structure_Role, Inferred, "Event structure", "event_structure");
      Class (16#00D6#, Diagram, Node_Role, Inferred, "Event Data Node", "event_data_node");
      Class (16#00D7#, Diagram, Terminal_Role, Inferred, "Event Data Node terminal", "event_data_terminal");
      Class (16#00D8#, Diagram, Terminal_Role, Inferred, "Event structure timeout terminal", "event_timeout_terminal");
      Class (16#00DF#, Diagram, Terminal_Role, Inferred, "Time stamp", "time_stamp");
      Class (16#00E0#, Diagram, Terminal_Role, Confirmed, "Numeric display", "numeric_display");
      Class (16#00E2#, Diagram, Terminal_Role, Inferred, "Waveform (0x00e2)", "waveform00e2");
      Class (16#00E5#, Diagram, Unknown_Role, Inferred, "Polymorphic instance selector", "polymorphic_selector");
      Class (16#00E6#, Diagram, Terminal_Role, Inferred, "Listbox", "listbox");
      Class (16#00EB#, Diagram, Node_Role, Inferred, "Register For Events", "register_for_events");
      Class (16#00EC#, Diagram, Terminal_Role, Inferred, "Register For Events terminal",
             "register_for_events_terminal");
      Class (16#00ED#, Diagram, Node_Role, Inferred, ".NET Constructor Node", "constructor_node");
      Class (16#00F4#, Diagram, Node_Role, Inferred, "Event refnum node", "event_refnum_node");
      Class (16#00F5#, Diagram, Terminal_Role, Inferred, "Event refnum node terminal", "event_refnum_terminal");
      Class (16#00F9#, Diagram, Terminal_Role, Inferred, "Timed Loop terminal", "timed_loop_terminal");
      Class (16#00FB#, Diagram, Structure_Role, Inferred, "Timed Loop", "timed_loop");
      Class (16#0103#, Diagram, Node_Role, Inferred, "Static VI Reference (strictly typed)",
             "strict_static_vi_reference");
      Class (16#0104#, Diagram, Node_Role, Inferred, "Class method call", "class_method_call");
      Class (16#0105#, Diagram, Node_Role, Inferred, "XNode", "xnode");
      Class (16#0106#, Diagram, Terminal_Role, Inferred, "XNode terminal", "xnode_terminal");
      Class (16#010B#, Diagram, Terminal_Role, Inferred, "Class method call part", "class_method_call_part");
      Class (16#010C#, Diagram, Terminal_Role, Inferred, "Refnum (VI Server, LabVIEW object)", "object_refnum");
      Class (16#0110#, Diagram, Terminal_Role, Inferred, "Property item", "property_item");
      Class (16#0111#, Diagram, Terminal_Role, Inferred, "Invoke parameter item (0x0111)", "invoke_parameter0111");
      Class (16#0112#, Diagram, Terminal_Role, Inferred, "Invoke parameter item (0x0112)", "invoke_parameter0112");
      Class (16#0113#, Diagram, Terminal_Role, Inferred, "Property item (class accessor)", "property_accessor_item");
      Class (16#0114#, Diagram, Node_Role, Inferred, "Initialize Array", "initialize_array");
      Class (16#0115#, Diagram, Terminal_Role, Inferred, "Initialize Array terminal", "initialize_array_terminal");
      Class (16#0116#, Diagram, Node_Role, Inferred, "Reshape Array", "reshape_array");
      Class (16#0117#, Diagram, Terminal_Role, Inferred, "Reshape Array terminal", "reshape_array_terminal");
      Class (16#011C#, Diagram, Structure_Role, Confirmed, "Array element viewport", "pane");
      Class (16#0120#, Diagram, Node_Role, Inferred, "Timed Loop node", "timed_loop_node");
      Class (16#0121#, Diagram, Structure_Role, Inferred, "Sequence frame", "sequence_frame");
      Class (16#0124#, Diagram, Node_Role, Inferred, "Class method call (0x0124)", "class_method_call0124");
      Class (16#012A#, Diagram, Structure_Role, Inferred, "MathScript Node", "math_script_node");
      Class (16#012B#, Diagram, Terminal_Role, Inferred, "MathScript Node terminal", "math_script_terminal");
      Class (16#0137#, Diagram, Frame_Role, Inferred, "MathScript Node frame", "math_script_frame");
      Class (16#0144#, Diagram, Terminal_Role, Inferred, "Feedback Node terminal (0x0144)", "feedback_terminal0144");
      Class (16#0145#, Diagram, Terminal_Role, Inferred, "Feedback Node init terminal",
             "feedback_initializer_terminal");
      Class (16#0146#, Diagram, Terminal_Role, Inferred, "Feedback Node terminal (0x0146)", "feedback_terminal0146");
      Class (16#0148#, Diagram, Node_Role, Inferred, "Shared variable node", "shared_variable");
      Class (16#0149#, Diagram, Terminal_Role, Inferred, "Shared variable node terminal", "shared_variable_terminal");
      Class (16#014A#, Diagram, Node_Role, Inferred, "Feedback Node", "feedback_node");
      Class (16#014B#, Diagram, Terminal_Role, Inferred, "Cluster arithmetic terminal", "primitive_cluster_terminal");
      Class (16#014D#, Diagram, Structure_Role, Inferred, "In Place Element structure", "in_place_element_structure");
      Class (16#014E#, Diagram, Terminal_Role, Inferred, "In Place Element border terminal",
             "in_place_border_terminal");
      Class (16#014F#, Diagram, Node_Role, Inferred, "In Place Element border node (0x014f)", "in_place_node014f");
      Class (16#0150#, Diagram, Node_Role, Inferred, "In Place Element border node (0x0150)", "in_place_node0150");
      Class (16#0152#, Diagram, Node_Role, Inferred, "In Place Element border node (0x0152)", "in_place_node0152");
      Class (16#0153#, Diagram, Node_Role, Inferred, "In Place Element node (0x0153)", "in_place_node0153");
      Class (16#0154#, Diagram, Terminal_Role, Inferred, "In Place Element part (0x0154)", "in_place_part0154");
      Class (16#0155#, Diagram, Terminal_Role, Inferred, "In Place node (0x0153) terminal", "in_place_terminal0155");
      Class (16#0156#, Diagram, Terminal_Role, Inferred, "In Place node (0x0150) terminal", "in_place_terminal0156");
      Class (16#0158#, Diagram, Terminal_Role, Inferred, "In Place Element part (0x0158)", "in_place_part0158");
      Class (16#0159#, Diagram, Terminal_Role, Inferred, "In Place Element part (0x0159)", "in_place_part0159");
      Class (16#015B#, Diagram, Terminal_Role, Inferred, "In Place Element part (0x015b)", "in_place_part015b");
      Class (16#015F#, Diagram, Terminal_Role, Inferred, "MathScript Node part", "math_script_part");
      Class (16#0163#, Diagram, Terminal_Role, Inferred, "In Place node (0x014f) terminal", "in_place_terminal0163");
      Class (16#0167#, Diagram, Node_Role, Inferred, "MathScript generated sub-VI", "math_script_sub_vi");
      Class (16#0169#, Diagram, Terminal_Role, Inferred, "Parallel instances terminal", "parallel_instances_terminal");
      Class (16#016A#, Diagram, Node_Role, Inferred, "Open Variable Connection", "open_variable_connection");
      Class (16#016C#, Diagram, Node_Role, Inferred, "Write Variable", "write_variable");
      Class (16#016D#, Diagram, Terminal_Role, Inferred, "Variable connection terminal",
             "variable_connection_terminal");
      Class (16#016E#, Diagram, Terminal_Role, Inferred, "Feedback Node initializer part", "feedback_initializer_part");
      Class (16#0170#, Diagram, Node_Role, Inferred, "Feedback Node initializer", "feedback_initializer");
      Class (16#0172#, Diagram, Node_Role, Inferred, "Merge Errors", "merge_errors");
      Class (16#0173#, Diagram, Terminal_Role, Inferred, "Merge Errors terminal", "merge_errors_terminal");
      Class (16#0176#, Diagram, Terminal_Role, Inferred, "For Loop conditional terminal",
             "for_loop_conditional_terminal");
      Class (16#0177#, Diagram, Decoration_Role, Inferred, "Comment attachment arrow", "attachment_arrow");
      Class (16#0183#, Diagram, Node_Role, Inferred, "Python Node", "python_node");
      Class (16#0184#, Diagram, Terminal_Role, Inferred, "Python Node terminal", "python_terminal");
      Class (16#0185#, Diagram, Terminal_Role, Inferred, "Set", "set");
      Class (16#0186#, Diagram, Terminal_Role, Inferred, "Map", "map");
      Class (16#018B#, Diagram, Node_Role, Shape_Only, "Node (0x018b)", "node018b");
      Class (16#018C#, Diagram, Terminal_Role, Shape_Only, "Node (0x018b) terminal", "terminal018c");
      Class (16#018D#, Diagram, Node_Role, Inferred, "Map/set node", "map_set_node");
      Class (16#018E#, Diagram, Terminal_Role, Inferred, "Map/set node terminal", "map_set_terminal");
      Class (16#018F#, Diagram, Terminal_Role, Inferred, "In Place Element part (0x018f)", "in_place_part018f");
      Class (16#0193#, Diagram, Node_Role, Inferred, "Call MATLAB Function", "matlab_node");
      Class (16#0194#, Diagram, Terminal_Role, Inferred, "Call MATLAB Function terminal", "matlab_terminal");
      Class (16#0009#, Panel, Part_Role, Inferred, "Chrome", "chrome");
      Class (16#000A#, Panel, Part_Role, Confirmed, "Label", "text_label");
      Class (16#000B#, Panel, Part_Role, Inferred, "Control part", "control_part");
      Class (16#000C#, Panel, Terminal_Cluster_Role, Confirmed, "Terminal cluster", "terminal_cluster");
      Class (16#000D#, Panel, Part_Role, Confirmed, "Enum/ring/boolean item list", "item_list");
      Class (16#0012#, Panel, Control_Role, Confirmed, "Control data object", "dco");
      Class (16#004C#, Panel, Root_Role, Confirmed, "Panel root frame", "panel_root");
      Class (16#004F#, Panel, Control_Role, Inferred, "Boolean", "boolean");
      Class (16#0050#, Panel, Control_Role, Confirmed, "Numeric", "numeric");
      Class (16#0051#, Panel, Control_Role, Inferred, "String", "string");
      Class (16#0052#, Panel, Container_Role, Inferred, "Array", "array");
      Class (16#0053#, Panel, Container_Role, Inferred, "Cluster", "cluster");
      Class (16#0055#, Panel, Control_Role, Inferred, "Refnum (queue, event, DVR)", "refnum");
      Class (16#0056#, Panel, Control_Role, Inferred, "Color box", "color_box");
      Class (16#0057#, Panel, Control_Role, Confirmed, "Enum/ring", "enum_ring");
      Class (16#0058#, Panel, Control_Role, Inferred, "Slide", "slide");
      Class (16#0059#, Panel, Control_Role, Inferred, "Meter/gauge", "gauge");
      Class (16#005B#, Panel, Control_Role, Inferred, "Path", "path");
      Class (16#005E#, Panel, Control_Role, Inferred, "Graph/chart", "graph");
      Class (16#005F#, Panel, Control_Role, Inferred, "Picture", "picture");
      Class (16#0064#, Panel, Container_Role, Inferred, "Type definition instance", "type_definition");
      Class (16#0068#, Panel, Part_Role, Confirmed, "Connector terminal", "connector_terminal");
      Class (16#007E#, Panel, Root_Role, Confirmed, "Panel root", "root");
      Class (16#007F#, Panel, Root_Role, Inferred, "Panel properties", "panel_properties");
      Class (16#008F#, Panel, Part_Role, Inferred, "Scale", "scale");
      Class (16#0094#, Panel, Control_Role, Inferred, "I/O name (channel, tag)", "io_name");
      Class (16#0095#, Panel, Part_Role, Inferred, "Combo box / I/O name text", "ring_text");
      Class (16#00AC#, Panel, Container_Role, Inferred, "Grouped controls", "control_group");
      Class (16#00AF#, Panel, Control_Role, Inferred, ".NET/ActiveX refnum", "automation_refnum");
      Class (16#00B5#, Panel, Control_Role, Inferred, "Combo box", "combo_box");
      Class (16#00B8#, Panel, Control_Role, Inferred, "Waveform", "waveform");
      Class (16#00C1#, Panel, Part_Role, Confirmed, "Tip strip", "tip_strip");
      Class (16#00C2#, Panel, Control_Role, Inferred, "Variant", "variant");
      Class (16#00C3#, Panel, Container_Role, Inferred, "Tab control", "tab_control");
      Class (16#00C7#, Panel, Container_Role, Inferred, "Tab control pages", "tab_pages");
      Class (16#00C8#, Panel, Container_Role, Inferred, "Tab page", "tab_page");
      Class (16#00CF#, Panel, Control_Role, Inferred, "Sub panel", "sub_panel");
      Class (16#00D2#, Panel, Part_Role, Inferred, "Legend/list item", "legend_item");
      Class (16#00DF#, Panel, Control_Role, Inferred, "Time stamp", "time_stamp");
      Class (16#00E0#, Panel, Part_Role, Confirmed, "Numeric display", "numeric_display");
      Class (16#00E1#, Panel, Control_Role, Inferred, "Table", "table");
      Class (16#00E2#, Panel, Control_Role, Inferred, "Waveform (0x00e2)", "waveform00e2");
      Class (16#00E6#, Panel, Control_Role, Inferred, "Listbox", "listbox");
      Class (16#00E7#, Panel, Part_Role, Inferred, "Graph legend", "graph_legend");
      Class (16#00EE#, Panel, Control_Role, Inferred, "IMAQ image", "image");
      Class (16#00EF#, Panel, Container_Role, Inferred, "Radio buttons", "radio_buttons");
      Class (16#00F2#, Panel, Part_Role, Inferred, "Mixed signal graph plot area", "mixed_signal_plot_area");
      Class (16#0101#, Panel, Root_Role, Shape_Only, "Panel record (0x0101)", "panel_record0101");
      Class (16#0102#, Panel, Control_Role, Inferred, "XControl", "xcontrol");
      Class (16#010C#, Panel, Control_Role, Inferred, "Refnum (VI Server, LabVIEW object)", "object_refnum");
      Class (16#011C#, Panel, Pane_Role, Confirmed, "Pane", "pane");
      Class (16#011D#, Panel, Pane_Role, Inferred, "Splitter bar", "splitter");
      Class (16#014C#, Panel, Control_Role, Inferred, "Enum (0x014c)", "enum014c");
      Class (16#0185#, Panel, Control_Role, Inferred, "Set", "set");
      Class (16#0186#, Panel, Control_Role, Inferred, "Map", "map");
      Attribute (Attribute_Space, 16#000#, Value_Coordinate, Inferred, "coordX");
      Attribute (Attribute_Space, 16#001#, Value_Coordinate, Inferred, "coordY");
      Attribute (Attribute_Space, 16#019#, Value_Number, Confirmed, "arrayElementValue");
      Attribute (Attribute_Space, 16#01F#, Value_Coordinate, Inferred, "relativeOffset");
      Attribute (Attribute_Space, 16#020#, Value_Color, Inferred, "cosmFgColor");
      Attribute (Attribute_Space, 16#021#, Value_Color, Inferred, "cosmColorB");
      Attribute (Attribute_Space, 16#022#, Value_Packed_Text, Inferred, "shortText");
      Attribute (Attribute_Space, 16#023#, Value_Number, Shape_Only, "field23");
      Attribute (Attribute_Space, 16#024#, Value_Color, Confirmed, "contentColor");
      Attribute (Attribute_Space, 16#028#, Value_Color, Confirmed, "backgroundColor");
      Attribute (Attribute_Space, 16#029#, Value_Number, Shape_Only, "value29");
      Attribute (Attribute_Space, 16#02A#, Value_Color, Inferred, "plotColor");
      Attribute (Attribute_Space, 16#02B#, Value_Color, Inferred, "borderColor");
      Attribute (Attribute_Space, 16#02E#, Value_Number, Shape_Only, "bufValue");
      Attribute (Attribute_Space, 16#03A#, Value_Ordinal, Inferred, "clumpNum");
      Attribute (Attribute_Space, 16#043#, Value_Number, Inferred, "conId");
      Attribute (Attribute_Space, 16#044#, Value_Ordinal, Confirmed, "conNum");
      Attribute (Attribute_Space, 16#048#, Value_Number, Inferred, "connectorTM");
      Attribute (Attribute_Space, 16#04D#, Value_Ordinal, Inferred, "dIdx");
      Attribute (Attribute_Space, 16#051#, Value_Number, Shape_Only, "dcoFiller");
      Attribute (Attribute_Space, 16#059#, Value_Flag, Inferred, "reservedFlag");
      Attribute (Attribute_Space, 16#05A#, Value_Flag, Inferred, "flag5A");
      Attribute (Attribute_Space, 16#05E#, Value_Number, Inferred, "packedPairOrId");
      Attribute (Attribute_Space, 16#061#, Value_Number, Inferred, "dsw");
      Attribute (Attribute_Space, 16#06F#, Value_Color, Confirmed, "fgColor");
      Attribute (Attribute_Space, 16#072#, Value_Ordinal, Inferred, "firstNodeIdx");
      Attribute (Attribute_Space, 16#074#, Value_Packed_Text, Inferred, "formatStyle");
      Attribute (Attribute_Space, 16#089#, Value_Number, Inferred, "howGrow");
      Attribute (Attribute_Space, 16#08A#, Value_Ordinal, Inferred, "i");
      Attribute (Attribute_Space, 16#08D#, Value_Number, Inferred, "imageResID");
      Attribute (Attribute_Space, 16#090#, Value_Ordinal, Inferred, "index");
      Attribute (Attribute_Space, 16#097#, Value_Number, Inferred, "inplace");
      Attribute (Attribute_Space, 16#09A#, Value_Number, Inferred, "instrStyle");
      Attribute (Attribute_Space, 16#09F#, Value_Number, Inferred, "lastSignalKind");
      Attribute (Attribute_Space, 16#0AF#, Value_Enum, Inferred, "masterPart");
      Attribute (Attribute_Space, 16#0B7#, Value_Point, Inferred, "minPaneSize");
      Attribute (Attribute_Space, 16#0BF#, Value_Point, Inferred, "nRC");
      Attribute (Attribute_Space, 16#0C0#, Value_Number, Inferred, "nVisItems");
      Attribute (Attribute_Space, 16#0C4#, Value_Packed_Text, Inferred, "nodeName");
      Attribute (Attribute_Space, 16#0C9#, Value_Number, Inferred, "oMId");
      Attribute (Attribute_Space, 16#0CA#, Value_Point, Inferred, "oRC");
      Attribute (Attribute_Space, 16#0CB#, Value_Number, Inferred, "objFlags");
      Attribute (Attribute_Space, 16#0CE#, Value_Ordinal, Inferred, "omidTypeDesc");
      Attribute (Attribute_Space, 16#0D0#, Value_Point, Inferred, "origin");
      Attribute (Attribute_Space, 16#0DA#, Value_Number, Inferred, "paneFlags");
      Attribute (Attribute_Space, 16#0DC#, Value_Ordinal, Confirmed, "paramIdx");
      Attribute (Attribute_Space, 16#0DD#, Value_Number, Inferred, "paramTableOffset");
      Attribute (Attribute_Space, 16#0DE#, Value_Ordinal, Inferred, "parmIndex");
      Attribute (Attribute_Space, 16#0DF#, Value_Enum, Inferred, "partRole");
      Attribute (Attribute_Space, 16#0E0#, Value_Ordinal, Inferred, "partOrder");
      Attribute (Attribute_Space, 16#0E8#, Value_Ordinal, Inferred, "preferredInstIndex");
      Attribute (Attribute_Space, 16#0E9#, Value_Number, Inferred, "primIndex");
      Attribute (Attribute_Space, 16#0EA#, Value_Number, Inferred, "primResID");
      Attribute (Attribute_Space, 16#0F8#, Value_Size, Inferred, "sizeExtent");
      Attribute (Attribute_Space, 16#106#, Value_Number, Inferred, "shortCount");
      Attribute (Attribute_Space, 16#114#, Value_Number, Confirmed, "stamp");
      Attribute (Attribute_Space, 16#115#, Value_Number, Inferred, "signalState");
      Attribute (Attribute_Space, 16#117#, Value_Unknown, Shape_Only, "oleCompoundFile");
      Attribute (Attribute_Space, 16#119#, Value_Color, Inferred, "structColor");
      Attribute (Attribute_Space, 16#120#, Value_Number, Inferred, "tableFlags");
      Attribute (Attribute_Space, 16#127#, Value_Number, Shape_Only, "tdOffset");
      Attribute (Attribute_Space, 16#128#, Value_Enum, Inferred, "termBMPs");
      Attribute (Attribute_Space, 16#129#, Value_Rect, Inferred, "termBounds");
      Attribute (Attribute_Space, 16#12A#, Value_Point, Inferred, "termHotPoint");
      Attribute (Attribute_Space, 16#12D#, Value_Number, Inferred, "textRecField");
      Attribute (Attribute_Space, 16#13A#, Value_Ordinal, Inferred, "typeDescIndex");
      Attribute (Attribute_Space, 16#144#, Value_Number, Inferred, "winFlags");
      Attribute (Attribute_Space, 16#158#, Value_Ordinal, Confirmed, "termListLength");
      Attribute (Attribute_Space, 16#159#, Value_Ordinal, Inferred, "refListLength");
      Attribute (Attribute_Space, 16#15A#, Value_Ordinal, Inferred, "hGrowNodeListLength");
      Attribute (Attribute_Space, 16#15B#, Value_Ordinal, Inferred, "dataTypeDesc");
      Attribute (Attribute_Space, 16#163#, Value_Rect, Inferred, "totalBounds");
      Attribute (Attribute_Space, 16#164#, Value_Rect, Inferred, "srcRect");
      Attribute (Attribute_Space, 16#17B#, Value_Number, Inferred, "annexDDOFlag");
      Attribute (Attribute_Space, 16#17C#, Value_Unknown, Shape_Only, "xcontrolVariant");
      Attribute (Attribute_Space, 16#1B2#, Value_Ordinal, Inferred, "cellPosRow");
      Attribute (Attribute_Space, 16#1B3#, Value_Ordinal, Inferred, "cellPosCol");
      Attribute (Attribute_Space, 16#1B8#, Value_Number, Inferred, "flags");
      Attribute (Attribute_Space, 16#1C0#, Value_Number, Inferred, "maxWordLength");
      Attribute (Attribute_Space, 16#1C1#, Value_Number, Inferred, "override");
      Attribute (Attribute_Space, 16#1C2#, Value_Number, Inferred, "overflow");
      Attribute (Attribute_Space, 16#1C3#, Value_Number, Inferred, "quantize");
      Attribute (Attribute_Space, 16#1E7#, Value_Wire_Table, Inferred, "compressedWireTable");
      Attribute (Attribute_Space, 16#1F5#, Value_F64, Inferred, "scaleDMin");
      Attribute (Attribute_Space, 16#1F6#, Value_F64, Inferred, "scaleDMax");
      Attribute (Attribute_Space, 16#1F7#, Value_F64, Inferred, "scaleDStart");
      Attribute (Attribute_Space, 16#1F8#, Value_F64, Inferred, "scaleDIncr");
      Attribute (Attribute_Space, 16#1F9#, Value_F64, Confirmed, "scaleDMinInc");
      Attribute (Attribute_Space, 16#1FA#, Value_F64, Confirmed, "scaleDMultiplier");
      Attribute (Attribute_Space, 16#220#, Value_F64, Inferred, "stdNumMin");
      Attribute (Attribute_Space, 16#221#, Value_F64, Inferred, "stdNumMax");
      Attribute (Attribute_Space, 16#222#, Value_F64, Inferred, "stdNumInc");
      Attribute (Attribute_Space, 16#231#, Value_Flattened, Confirmed, "propItemName");
      Attribute (Attribute_Space, 16#232#, Value_Number, Inferred, "propItemCode");
      Attribute (Attribute_Space, 16#23A#, Value_Unknown, Inferred, "dotNetTypeName");
      Attribute (Attribute_Space, 16#254#, Value_Enum, Inferred, "selectDefaultCase");
      Attribute (Attribute_Space, 16#255#, Value_Enum, Inferred, "selectNRightType");
      Attribute (Attribute_Space, 16#25A#, Value_Number, Inferred, "defaultData");
      Attribute (Attribute_Space, 16#25C#, Value_Number, Inferred, "parForIndexDistribution");
      Attribute (Attribute_Space, 16#25D#, Value_Number, Inferred, "stateData");
      Attribute (Attribute_Space, 16#25E#, Value_Point, Inferred, "minButSize");
      Attribute (Attribute_Space, 16#263#, Value_Number, Inferred, "parForNumStaticWorkers");
      Attribute (Attribute_Space, 16#266#, Value_Number, Inferred, "selectSelLabFlags");
      Attribute (Attribute_Space, 16#26C#, Value_Flattened, Inferred, "constValue");
      Attribute (Attribute_Space, 16#271#, Value_Flag, Inferred, "debuggingEnabled");
      Attribute (Attribute_Space, 16#275#, Value_Rect, Inferred, "savedSize");
      Attribute (Attribute_Space, 16#277#, Value_Flag, Inferred, "outputInstanceNumberFromP");
      Attribute (Attribute_Space, 16#27E#, Value_Enum, Inferred, "tunnelType");
      Attribute (Attribute_Space, 16#27F#, Value_Enum, Inferred, "defaultTunnelType");
      Attribute (Attribute_Space, 16#280#, Value_Flag, Inferred, "fpgaImplementation");
      Attribute (Attribute_Space, 16#286#, Value_Enum, Inferred, "mouseWheelSupport");
      Attribute (Attribute_Space, 16#28F#, Value_Flag, Inferred, "defaultValueMatchesCtlVI");
      Attribute (Attribute_Space, 16#291#, Value_Flag, Inferred, "fpgaEnableBoundsMux");
      Attribute (Opcode_Space, 16#19#, Value_Text, Inferred, "description");
      Attribute (Opcode_Space, 16#1F#, Value_Rect, Inferred, "size");
      Attribute (Opcode_Space, 16#20#, Value_Text, Inferred, "item_label");
      Attribute (Opcode_Space, 16#22#, Value_Text, Inferred, "caption");
      Attribute (Opcode_Space, 16#23#, Value_Rect, Inferred, "rect23");
      Attribute (Opcode_Space, 16#24#, Value_Unknown, Inferred, "container24");
      Attribute (Opcode_Space, 16#26#, Value_Rect, Inferred, "rect26");
      Attribute (Opcode_Space, 16#27#, Value_Text, Inferred, "plot_name");
      Attribute (Opcode_Space, 16#2D#, Value_Rect, Inferred, "bounds");
      Attribute (Opcode_Space, 16#2E#, Value_String_Table, Inferred, "string_table");
      Attribute (Opcode_Space, 16#44#, Value_Unknown, Inferred, "container44");
      Attribute (Opcode_Space, 16#4A#, Value_Rect, Inferred, "type_bounds");
      Attribute (Opcode_Space, 16#4C#, Value_Rect, Inferred, "d_bounds");
      Attribute (Opcode_Space, 16#5F#, Value_Rect, Inferred, "doc_bounds");
      Attribute (Opcode_Space, 16#62#, Value_Rect, Inferred, "dyn_bounds");
      Attribute (Opcode_Space, 16#64#, Value_Unknown, Inferred, "container64");
      Attribute (Opcode_Space, 16#74#, Value_Text, Inferred, "format_string");
      Attribute (Opcode_Space, 16#8C#, Value_Text, Inferred, "xnode_terminal_text");
      Attribute (Opcode_Space, 16#A4#, Value_Path, Inferred, "path");
      Attribute (Opcode_Space, 16#B6#, Value_Text, Inferred, "method_name");
      Attribute (Opcode_Space, 16#C4#, Value_Text, Inferred, "symbol_name");
      Attribute (Opcode_Space, 16#D6#, Value_Rect, Inferred, "p_bounds");
      Attribute (Opcode_Space, 16#FA#, Value_Unknown, Inferred, "menu");
      Attribute (Reference_Space, 16#019#, Value_Oid, Confirmed, "childRef");
      Attribute (Reference_Space, 16#01F#, Value_Oid, Confirmed, "ownerRef");
      Attribute (Reference_Space, 16#04F#, Value_Oid, Inferred, "dcoRef");
      Attribute (Reference_Space, 16#050#, Value_Oid, Inferred, "dcoAggRef");
      Attribute (Reference_Space, 16#053#, Value_Oid, Inferred, "ddoRef");
      Attribute (Reference_Space, 16#113#, Value_Oid, Inferred, "srcDCORef");
      Attribute (Reference_Space, 16#1BD#, Value_Oid, Inferred, "loopLimitDCORef");
      Attribute (Reference_Space, 16#1CF#, Value_Oid, Inferred, "poserRef");
      Attribute (Reference_Space, 16#1D0#, Value_Oid, Inferred, "dataValRefDCORef");
      Attribute (Reference_Space, 16#1E2#, Value_Oid, Inferred, "tunnelLinkRef");
      Attribute (Reference_Space, 16#289#, Value_Oid, Inferred, "attachedObjectRef");
      Attribute (Reference_Space, 16#28A#, Value_Oid, Inferred, "attachmentRef");
      Attribute (List_Space, 16#15#, Value_Unknown, Inferred, "array_index");
      Attribute (List_Space, 16#19#, Value_Unknown, Inferred, "entry");
      Attribute (List_Space, 16#25#, Value_Unknown, Inferred, "font_run_list");
      Attribute (List_Space, 16#56#, Value_Unknown, Inferred, "selector_range_list");
      Attribute (List_Space, 16#57#, Value_Unknown, Inferred, "selector_range_list_alt");
      Attribute (List_Space, 16#58#, Value_Unknown, Inferred, "selector_string_pool");
      Attribute (Token_Space, 16#1019#, Value_Unknown, Shape_Only, "smallValueProperty");
      Attribute (Token_Space, 16#1022#, Value_Unknown, Inferred, "terminalClusterRole");
      Attribute (Token_Space, 16#1025#, Value_Unknown, Confirmed, "textStyleRuns");
      Attribute (Token_Space, 16#1049#, Value_Unknown, Shape_Only, "diagramProperty");
      Attribute (Token_Space, 16#1055#, Value_Unknown, Confirmed, "structureChildReflist");
      Attribute (Token_Space, 16#108D#, Value_Unknown, Inferred, "textAppearanceFlag");
      Attribute (Token_Space, 16#10E1#, Value_Unknown, Inferred, "controlStyleCount");
      Attribute (Token_Space, 16#1110#, Value_Unknown, Confirmed, "viewportSlot1");
      Attribute (Token_Space, 16#1114#, Value_Unknown, Inferred, "viewportSlot2");
      Attribute (Token_Space, 16#1118#, Value_Unknown, Inferred, "tipStripEnabled");
      Attribute (Token_Space, 16#111F#, Value_Unknown, Inferred, "subPartShapeCount");
      Attribute (Token_Space, 16#112D#, Value_Unknown, Inferred, "textElementPresent");
      Attribute (Token_Space, 16#114E#, Value_Unknown, Shape_Only, "diagramFrameStyle");
      Attribute (Token_Space, 16#11EA#, Value_Unknown, Inferred, "enumRingCount");
      Attribute (Token_Space, 16#11EB#, Value_Unknown, Inferred, "enumRingProperty");
      Attribute (Token_Space, 16#1205#, Value_Unknown, Shape_Only, "decorationProperty");
      Attribute (Token_Space, 16#1215#, Value_Unknown, Inferred, "caseSeqParamA");
      Attribute (Token_Space, 16#1216#, Value_Unknown, Inferred, "caseSeqParamB");
      Attribute (Token_Space, 16#1217#, Value_Unknown, Inferred, "caseSeqParamC");
      Attribute (Token_Space, 16#154B#, Value_Unknown, Inferred, "wizID");
      Type_Code ("void_type", 16#00#, Void_Family);
      Type_Code ("i8", 16#01#, Integer_Family);
      Type_Code ("i16", 16#02#, Integer_Family);
      Type_Code ("i32", 16#03#, Integer_Family);
      Type_Code ("i64", 16#04#, Integer_Family);
      Type_Code ("u8", 16#05#, Integer_Family);
      Type_Code ("u16", 16#06#, Integer_Family);
      Type_Code ("u32", 16#07#, Integer_Family);
      Type_Code ("u64", 16#08#, Integer_Family);
      Type_Code ("sgl", 16#09#, Float_Family);
      Type_Code ("dbl", 16#0A#, Float_Family);
      Type_Code ("ext", 16#0B#, Float_Family);
      Type_Code ("complex_sgl", 16#0C#, Complex_Family);
      Type_Code ("complex_dbl", 16#0D#, Complex_Family);
      Type_Code ("complex_ext", 16#0E#, Complex_Family);
      Type_Code ("enum_u8", 16#15#, Enum_Family);
      Type_Code ("enum_u16", 16#16#, Enum_Family);
      Type_Code ("enum_u32", 16#17#, Enum_Family);
      Type_Code ("unit_sgl", 16#19#, Float_Family);
      Type_Code ("unit_dbl", 16#1A#, Float_Family);
      Type_Code ("unit_ext", 16#1B#, Float_Family);
      Type_Code ("unit_complex_sgl", 16#1C#, Complex_Family);
      Type_Code ("unit_complex_dbl", 16#1D#, Complex_Family);
      Type_Code ("unit_complex_ext", 16#1E#, Complex_Family);
      Type_Code ("boolean_u16", 16#20#, Boolean_Family);
      Type_Code ("boolean", 16#21#, Boolean_Family);
      Type_Code ("string", 16#30#, String_Family);
      Type_Code ("path", 16#32#, Path_Family);
      Type_Code ("picture", 16#33#, Picture_Family);
      Type_Code ("c_string", 16#34#, String_Family);
      Type_Code ("pascal_string", 16#35#, String_Family);
      Type_Code ("tag", 16#37#, Tag_Family);
      Type_Code ("sub_string", 16#3F#, String_Family);
      Type_Code ("array", 16#40#, Array_Family);
      Type_Code ("array_data_pointer", 16#41#, Array_Family);
      Type_Code ("sub_array", 16#4F#, Array_Family);
      Type_Code ("cluster", 16#50#, Cluster_Family);
      Type_Code ("cluster_variant", 16#51#, Other_Family);
      Type_Code ("variant", 16#53#, Variant_Family);
      Type_Code ("measure_data", 16#54#, Other_Family);
      Type_Code ("complex_fixed_point", 16#5E#, Other_Family);
      Type_Code ("fixed_point", 16#5F#, Fixed_Point_Family);
      Type_Code ("block", 16#60#, Other_Family);
      Type_Code ("type_block", 16#61#, Other_Family);
      Type_Code ("void_block", 16#62#, Other_Family);
      Type_Code ("aligned_block", 16#63#, Other_Family);
      Type_Code ("repeated_block", 16#64#, Other_Family);
      Type_Code ("alignment_marker", 16#65#, Other_Family);
      Type_Code ("refnum", 16#70#, Refnum_Family);
      Type_Code ("typed_refnum", 16#71#, Refnum_Family);
      Type_Code ("set", 16#73#, Other_Family);
      Type_Code ("map", 16#74#, Other_Family);
      Type_Code ("ptr", 16#80#, Other_Family);
      Type_Code ("ptr_to", 16#83#, Other_Family);
      Type_Code ("function", 16#F0#, Function_Family);
      Type_Code ("type_def", 16#F1#, Typedef_Family);
      Type_Code ("poly_vi", 16#F2#, Other_Family);
      Type_Code ("untyped", 16#FF#, Other_Family);
      Link_Kind ("AXDT", Shape_Only);
      Link_Kind ("AXVT", Shape_Only);
      Link_Kind ("BSVR", Shape_Only);
      Link_Kind ("DDPI", Shape_Only);
      Link_Kind ("DNCL", Shape_Only);
      Link_Kind ("DNDA", Shape_Only);
      Link_Kind ("DNVA", Shape_Only);
      Link_Kind ("DNVC", Shape_Only);
      Link_Kind ("DOPI", Shape_Only);
      Link_Kind ("DRPI", Shape_Only);
      Link_Kind ("DSDS", Shape_Only);
      Link_Kind ("DSEF", Shape_Only);
      Link_Kind ("DSSC", Shape_Only);
      Link_Kind ("DSSV", Shape_Only);
      Link_Kind ("DSVr", Shape_Only);
      Link_Kind ("DyOM", Shape_Only);
      Link_Kind ("EiVr", Shape_Only);
      Link_Kind ("FPPI", Shape_Only);
      Link_Kind ("GUGV", Shape_Only);
      Link_Kind ("H2CC", Shape_Only);
      Link_Kind ("HXCI", Shape_Only);
      Link_Kind ("HpEr", Shape_Only);
      Link_Kind ("HpVr", Shape_Only);
      Link_Kind ("IUIV", Shape_Only);
      Link_Kind ("IUVI", Inferred);
      Link_Kind ("IVOV", Inferred);
      Link_Kind ("NEXF", Shape_Only);
      Link_Kind ("NSCR", Shape_Only);
      Link_Kind ("PNOM", Shape_Only);
      Link_Kind ("PUPV", Shape_Only);
      Link_Kind ("RCFL", Shape_Only);
      Link_Kind ("RVPI", Shape_Only);
      Link_Kind ("SVVI", Shape_Only);
      Link_Kind ("TCPI", Shape_Only);
      Link_Kind ("TDCC", Shape_Only);
      Link_Kind ("V2CC", Shape_Only);
      Link_Kind ("VIAV", Shape_Only);
      Link_Kind ("VICC", Shape_Only);
      Link_Kind ("VIGV", Shape_Only);
      Link_Kind ("VIIV", Shape_Only);
      Link_Kind ("VILB", Inferred);
      Link_Kind ("VIPI", Shape_Only);
      Link_Kind ("VIPR", Shape_Only);
      Link_Kind ("VIPV", Shape_Only);
      Link_Kind ("VIVI", Shape_Only);
      Link_Kind ("VIVr", Shape_Only);
      Link_Kind ("VIXC", Shape_Only);
      Link_Kind ("VIXN", Shape_Only);
      Link_Kind ("VRPI", Shape_Only);
      Link_Kind ("XCXI", Shape_Only);
      Link_Kind ("XNVI", Shape_Only);
      Link_Kind ("XNXI", Shape_Only);
      Refnum_Kind (0, "generic");
      Refnum_Kind (1, "data_log");
      Refnum_Kind (2, "byte_stream");
      Refnum_Kind (3, "device");
      Refnum_Kind (4, "occurrence");
      Refnum_Kind (5, "tcp_connection");
      Refnum_Kind (7, "auto_ref");
      Refnum_Kind (8, "lv_object_control");
      Refnum_Kind (9, "menu");
      Refnum_Kind (11, "imaq");
      Refnum_Kind (13, "data_socket");
      Refnum_Kind (14, "visa");
      Refnum_Kind (15, "ivi");
      Refnum_Kind (16, "udp_connection");
      Refnum_Kind (17, "notifier");
      Refnum_Kind (18, "queue");
      Refnum_Kind (19, "irda_connection");
      Refnum_Kind (20, "user_defined");
      Refnum_Kind (21, "user_defined_tag");
      Refnum_Kind (23, "event_registration");
      Refnum_Kind (24, "dot_net");
      Refnum_Kind (25, "user_event");
      Refnum_Kind (27, "callback");
      Refnum_Kind (29, "user_defined_tag_flattened");
      Refnum_Kind (30, "class_instance");
      Refnum_Kind (31, "bluetooth_connection");
      Refnum_Kind (32, "data_value_reference");
      Refnum_Kind (33, "fifo");
      Refnum_Kind (34, "tdms_file");
      Measure_Flavour (1, "old_float64_waveform");
      Measure_Flavour (2, "int16_waveform");
      Measure_Flavour (3, "float64_waveform");
      Measure_Flavour (5, "float32_waveform");
      Measure_Flavour (6, "time_stamp");
      Measure_Flavour (7, "digital_data");
      Measure_Flavour (8, "digital_waveform");
      Measure_Flavour (9, "dynamic_data");
      Measure_Flavour (10, "float_ext_waveform");
      Measure_Flavour (11, "uint8_waveform");
      Measure_Flavour (12, "uint16_waveform");
      Measure_Flavour (13, "uint32_waveform");
      Measure_Flavour (14, "int8_waveform");
      Measure_Flavour (15, "int32_waveform");
      Measure_Flavour (16, "complex64_waveform");
      Measure_Flavour (17, "complex128_waveform");
      Measure_Flavour (18, "complex_ext_waveform");
      Measure_Flavour (19, "int64_waveform");
      Measure_Flavour (20, "uint64_waveform");
      Primitive (1044, No_Basis, "");
      Primitive (1045, Review, "Complex To Polar");
      Primitive (1046, Review, "Re/Im To Complex");
      Primitive (1047, No_Basis, "");
      Primitive (1050, Adjacency, "Add");
      Primitive (1051, Corpus_Label, "Subtract");
      Primitive (1052, Corpus_Label, "Multiply");
      Primitive (1053, Corpus_Label, "Divide");
      Primitive (1054, No_Basis, "");
      Primitive (1056, Review, "Quotient & Remainder");
      Primitive (1057, Corpus_Label, "Increment");
      Primitive (1058, Corpus_Label, "Decrement");
      Primitive (1059, No_Basis, "");
      Primitive (1060, Corpus_Label, "Square Root");
      Primitive (1061, Adjacency, "And");
      Primitive (1062, Adjacency, "Or");
      Primitive (1063, Corpus_Label, "Exclusive Or");
      Primitive (1064, Adjacency, "Not");
      Primitive (1069, No_Basis, "");
      Primitive (1070, Corpus_Label, "Random Number (0-1)");
      Primitive (1072, No_Basis, "");
      Primitive (1076, No_Basis, "");
      Primitive (1077, Corpus_Label, "Path To String");
      Primitive (1078, Corpus_Label, "String To Path");
      Primitive (1081, Corpus_Label, "Logical Shift");
      Primitive (1082, No_Basis, "");
      Primitive (1083, Corpus_Label, "First Call?");
      Primitive (1086, No_Basis, "");
      Primitive (1102, Corpus_Label, "Equal?");
      Primitive (1103, Review, "Greater Or Equal?");
      Primitive (1104, Review, "Less Or Equal?");
      Primitive (1105, Corpus_Label, "Not Equal?");
      Primitive (1108, Corpus_Label, "Max & Min");
      Primitive (1110, Corpus_Label, "Greater?");
      Primitive (1111, Corpus_Label, "Less?");
      Primitive (1112, Corpus_Label, "Empty String/Path?");
      Primitive (1113, Corpus_Label, "Equal To 0?");
      Primitive (1114, Corpus_Label, "Greater Or Equal To 0?");
      Primitive (1115, Corpus_Label, "Less Or Equal To 0?");
      Primitive (1116, Corpus_Label, "Not Equal To 0?");
      Primitive (1117, Corpus_Label, "Greater Than 0?");
      Primitive (1118, Corpus_Label, "Less Than 0?");
      Primitive (1120, Corpus_Label, "Sort 1D Array");
      Primitive (1127, Corpus_Label, "In Range and Coerce");
      Primitive (1128, Corpus_Label, "Not A Number/Path/Refnum?");
      Primitive (1140, Corpus_Label, "To Byte Integer");
      Primitive (1141, Adjacency, "To Word Integer");
      Primitive (1142, Corpus_Label, "To Long Integer");
      Primitive (1143, Adjacency, "To Unsigned Byte Integer");
      Primitive (1144, Corpus_Label, "To Unsigned Word Integer");
      Primitive (1145, Corpus_Label, "To Unsigned Long Integer");
      Primitive (1146, Adjacency, "To Single Precision Float");
      Primitive (1147, Corpus_Label, "To Double Precision Float");
      Primitive (1150, Review, "Mantissa & Exponent");
      Primitive (1155, Review, "To Quad Integer");
      Primitive (1156, Review, "To Unsigned Quad Integer");
      Primitive (1162, Review, "Swap Bytes");
      Primitive (1163, Review, "Swap Words");
      Primitive (1164, Corpus_Label, "Flatten To String");
      Primitive (1165, Review, "Unflatten From String");
      Primitive (1166, Corpus_Label, "Type Cast");
      Primitive (1167, Corpus_Label, "Boolean To (0,1)");
      Primitive (1168, Review, "Array To Cluster");
      Primitive (1169, Corpus_Label, "Cluster To Array");
      Primitive (1170, No_Basis, "");
      Primitive (1171, No_Basis, "");
      Primitive (1180, Corpus_Label, "Number To Decimal String");
      Primitive (1181, Review, "Number To Hexadecimal String");
      Primitive (1184, Corpus_Label, "Decimal String To Number");
      Primitive (1185, Review, "Hexadecimal String To Number");
      Primitive (1187, Review, "Fract/Exp String To Number");
      Primitive (1188, Review, "To Upper Case");
      Primitive (1189, Corpus_Label, "To Lower Case");
      Primitive (1200, Review, "Sine");
      Primitive (1201, Review, "Cosine");
      Primitive (1210, Review, "Logarithm Base 10");
      Primitive (1212, Review, "Power Of 10");
      Primitive (1213, Review, "Power Of X");
      Primitive (1300, Corpus_Label, "Tick Count (ms)");
      Primitive (1302, Corpus_Label, "Wait (ms)");
      Primitive (1303, Corpus_Label, "Get Date/Time In Seconds");
      Primitive (1308, Review, "Date/Time To Seconds");
      Primitive (1309, Review, "Seconds To Date/Time");
      Primitive (1327, Corpus_Label, "Wait Until Next ms Multiple");
      Primitive (1340, Corpus_Label, "One Button Dialog");
      Primitive (1341, Corpus_Label, "Two Button Dialog");
      Primitive (1350, Review, "Stop");
      Primitive (1352, Review, "Quit LabVIEW");
      Primitive (1419, Corpus_Label, "Build Path");
      Primitive (1420, Corpus_Label, "Strip Path");
      Primitive (1421, Review, "Is Path And Not Empty?");
      Primitive (1422, Review, "Array Of Strings To Path");
      Primitive (1423, Review, "Path To Array Of Strings");
      Primitive (1425, Corpus_Label, "VI Library");
      Primitive (1426, Corpus_Label, "Current VI's Path");
      Primitive (1502, Corpus_Label, "String Length");
      Primitive (1503, Corpus_Label, "String Subset");
      Primitive (1506, Review, "Number To Fractional String");
      Primitive (1510, Corpus_Label, "Pick Line");
      Primitive (1516, Corpus_Label, "Select");
      Primitive (1534, Review, "Scan Value");
      Primitive (1535, Corpus_Label, "Match Pattern");
      Primitive (1537, Review, "Reverse String");
      Primitive (1538, Corpus_Label, "Search/Split String");
      Primitive (1539, Corpus_Label, "Spreadsheet String To Array");
      Primitive (1540, Corpus_Label, "Array To Spreadsheet String");
      Primitive (1606, Adjacency, "Rotate Left With Carry");
      Primitive (1607, Corpus_Label, "Rotate Right With Carry");
      Primitive (1608, Corpus_Label, "String To Byte Array");
      Primitive (1609, Corpus_Label, "Byte Array To String");
      Primitive (1701, No_Basis, "");
      Primitive (1710, Review, "IP To String");
      Primitive (1711, Review, "String To IP");
      Primitive (1713, Review, "TCP Close Connection");
      Primitive (1714, Review, "TCP Write");
      Primitive (1715, Review, "TCP Open Connection");
      Primitive (1716, Review, "TCP Read");
      Primitive (1723, Review, "UDP Open");
      Primitive (1724, Review, "UDP Read");
      Primitive (1725, Review, "UDP Write");
      Primitive (1726, Review, "UDP Close");
      Primitive (1809, Corpus_Label, "Array Size");
      Primitive (1814, Adjacency, "Number To Boolean Array");
      Primitive (1815, Corpus_Label, "Boolean Array To Number");
      Primitive (1900, Corpus_Label, "Reverse 1D Array");
      Primitive (1901, Corpus_Label, "Search 1D Array");
      Primitive (1902, Corpus_Label, "Transpose 2D Array");
      Primitive (1903, Corpus_Label, "Add Array Elements");
      Primitive (1904, Review, "Multiply Array Elements");
      Primitive (1905, No_Basis, "");
      Primitive (1906, No_Basis, "");
      Primitive (1907, Corpus_Label, "Array Max & Min");
      Primitive (1908, Review, "Split 1D Array");
      Primitive (1909, Review, "Threshold 1D Array");
      Primitive (1910, Corpus_Label, "Or Array Elements");
      Primitive (1911, Corpus_Label, "And Array Elements");
      Primitive (1922, Review, "VISA Close");
      Primitive (1925, No_Basis, "");
      Primitive (1926, No_Basis, "");
      Primitive (1927, Review, "VISA Clear");
      Primitive (1993, Corpus_Label, "VISA Lock");
      Primitive (1999, Corpus_Label, "Call Chain");
      Primitive (2010, Review, "TDMS Write");
      Primitive (2011, Review, "TDMS Read");
      Primitive (2012, Review, "TDMS Open");
      Primitive (2013, Review, "TDMS Close");
      Primitive (2014, Review, "TDMS Set Properties");
      Primitive (2016, Review, "TDMS List Contents");
      Primitive (2073, Corpus_Label, "Create User Event");
      Primitive (2074, Corpus_Label, "Generate User Event");
      Primitive (2075, Corpus_Label, "Destroy User Event");
      Primitive (2076, Corpus_Label, "Unregister For Events");
      Primitive (2401, No_Basis, "");
      Primitive (2408, Corpus_Label, "New Data Value Reference");
      Primitive (2409, Corpus_Label, "Delete Data Value Reference");
      Primitive (2456, No_Basis, "");
      Primitive (2457, No_Basis, "");
      Primitive (2458, No_Basis, "");
      Primitive (3913, No_Basis, "");
      Primitive (3914, Corpus_Label, "Search and Replace String");
      Primitive (5560, Review, "To Time Stamp");
      Primitive (5566, Review, "Fixed-Point To Integer Cast");
      Primitive (5567, Review, "Integer To Fixed-Point Cast");
      Primitive (8003, Corpus_Label, "Variant To Data");
      Primitive (8010, Corpus_Label, "Open VI Reference");
      Primitive (8011, Corpus_Label, "Close Reference");
      Primitive (8012, No_Basis, "");
      Primitive (8014, No_Basis, "");
      Primitive (8015, Corpus_Label, "New VI Object");
      Primitive (8016, Corpus_Label, "To More Specific Class");
      Primitive (8017, Review, "To More Generic Class");
      Primitive (8018, Review, "Preserve Run-Time Class");
      Primitive (8050, Corpus_Label, "Open/Create/Replace File");
      Primitive (8051, Review, "Read From Binary File");
      Primitive (8052, Corpus_Label, "Close File");
      Primitive (8053, Review, "Copy");
      Primitive (8055, Corpus_Label, "Create Folder");
      Primitive (8056, Corpus_Label, "Delete");
      Primitive (8058, Corpus_Label, "File Dialog");
      Primitive (8062, Review, "Get File Position");
      Primitive (8063, Corpus_Label, "Get File Size");
      Primitive (8065, Review, "Get Permissions");
      Primitive (8068, Review, "Move");
      Primitive (8070, Corpus_Label, "Read from Text File");
      Primitive (8073, Corpus_Label, "Set File Position");
      Primitive (8074, Review, "Set File Size");
      Primitive (8076, Review, "Set Permissions");
      Primitive (8078, Review, "Write To Binary File");
      Primitive (8080, Corpus_Label, "Write to Text File");
      Primitive (8082, Corpus_Label, "File/Directory Info");
      Primitive (8083, Review, "List Folder");
      Primitive (8100, Corpus_Label, "Format Date/Time String");
      Primitive (8201, Corpus_Label, "To Variant");
      Primitive (8202, Review, "Flattened String To Variant");
      Primitive (8203, Corpus_Label, "Variant To Flattened String");
      Primitive (8204, Corpus_Label, "Set Variant Attribute");
      Primitive (8205, Corpus_Label, "Get Variant Attribute");
      Primitive (8206, No_Basis, "");
      Primitive (8401, No_Basis, "");
      Primitive (8402, No_Basis, "");
      Primitive (8507, Review, "Matrix Size");
      Primitive (9000, Corpus_Label, "Current VI's Menubar");
      Primitive (9003, No_Basis, "");
      Primitive (9004, No_Basis, "");
      Primitive (9005, No_Basis, "");
      Primitive (9006, No_Basis, "");
      Primitive (9102, No_Basis, "");
      Primitive (9104, Corpus_Label, "Send Notification");
      Primitive (9105, Corpus_Label, "Wait on Notification");
      Primitive (9108, Corpus_Label, "Obtain Queue");
      Primitive (9109, Corpus_Label, "Release Queue");
      Primitive (9110, Corpus_Label, "Get Queue Status");
      Primitive (9111, Corpus_Label, "Enqueue Element");
      Primitive (9112, No_Basis, "");
      Primitive (9113, No_Basis, "");
      Primitive (9114, No_Basis, "");
      Primitive (9129, No_Basis, "");
      Primitive (9130, No_Basis, "");
      Primitive (23059, Review, "Square");
      Primitive (23060, No_Basis, "");
      Primitive (23063, Corpus_Label, "Empty Array?");
      Primitive (23067, No_Basis, "");
      Primitive (24002, No_Basis, "");
      Primitive (24130, No_Basis, "");
      Primitive (24201, Corpus_Label, "Flatten To JSON");
      Primitive (24202, Review, "Unflatten From JSON");
      Primitive (24206, Review, "Open Python Session");
      Primitive (24207, Review, "Close Python Session");
      for P of Lw.Primitive_Offsets.Offsets loop
         Terminal (P);
      end loop;
      Rule_Info (Header_Copy, "header_copy", T_File,
                 "the info area begins with a copy of the 32-byte file header; bytes: the copy the file holds");
      Rule_Info (Reserved_Words, "reserved_words", T_File,
                 "the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file holds");
      Rule_Info (Data_Size, "data_size", T_File,
                 "the header's data size is the info offset less the data offset; bytes: the word the file holds");
      Rule_Info (Data_Lead, "data_lead", T_File,
                 "the first section of the data area starts at the data offset; bytes: what lies before it");
      Rule_Info (Trailing_Bytes, "trailing_bytes", T_File,
                 "the file ends where the info area ends; bytes: what follows it");
      Rule_Info (Section_Gap, "section_gap", T_Section,
                 "a section's stored bytes are followed by zero bytes up to the next multiple of 4; bytes: "
                 & "what follows them up to the next section or the info area");
      Rule_Info (Descriptor_Word8, "descriptor_word8", T_Section,
                 "the word at offset 8 of a section descriptor is zero; bytes: the word the file holds");
      Rule_Info (Descriptor_Word16, "descriptor_word16", T_Section,
                 "the word at offset 16 of a section descriptor is zero; bytes: the word the file holds");
      Rule_Info (Heap_Length, "heap_length", T_Heap,
                 "a heap begins with its body length less 4; bytes: the word the file holds");
      Rule_Info (Type_Length, "type_length", T_Type,
                 "a type descriptor begins with its own length; bytes: the word the file holds, which for a base "
                 & "nested in a typedef exceeds its extent");
      Rule_Info (Link_Count, "link_count", T_Link_List,
                 "a link list's entry count is the number of links it holds; bytes: the count the file holds where the "
                 & "walk stopped early");
      Rule_Info (Link_Terminator, "link_terminator", T_Link_List,
                 "a link list ends with the word 3; bytes: the word the file holds");
      Rule_Info (Row_Range, "row_range", "every row a field names lies inside its table");
      Rule_Info (Span_Range, "span_range", "every span lies inside the pool");
      Rule_Info (Table_Code, "table_code", "a table field names a table that can hold the row");
      Rule_Info (Lw.Rules.File_Row, "file_row", T_File, "LW_T_FILE has exactly one row");
      Rule_Info (Block_Order, "block_order", T_Section, "the sections of one tag are contiguous");
      Rule_Info (Data_Order, "data_order", T_Section, "data_order numbers the sections 0 to n-1");
      Rule_Info (Name_Order, "name_order", T_Section,
                 "name_order numbers the named sections 0 to n-1, and an unnamed section has an empty name");
      Rule_Info (Section_Body, "section_body", T_Section,
                 "each head row belongs to exactly one section and names it back");
      Rule_Info (Deviation_Target, "deviation_target", T_Deviation,
                 "a deviation names a row of its rule's table, with bytes of the rule's size");
      Rule_Info (Heap_Records, "heap_records", T_Heap,
                 "the heaps, then the c heaps, own consecutive runs of records in section order");
      Rule_Info (Record_Scope, "record_scope", T_Record,
                 "scopes nest, and only an unclosed scope's record lies open at the end of its heap");
      Rule_Info (Record_Form, "record_form", T_Record, "a record's fields can be written as one record form");
      Rule_Info (Item_Form, "item_form", T_Item, "an item's kind and value fit the list that holds it");
      Rule_Info (Typed_Form, "typed_form", T_Section, "the rows of a typed section can be written as its body");
      Rule_Info (C_Heap_Values, "c_heap_values", T_C_Heap,
                 "a c heap holds one value per object or reference whose oid tag 0xfd stands bare, and four per "
                 & "number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, "
                 & "0x10d, 0x129, 0x163 or 0x164");
      Count (T_Enum_Value) := Big (Counts (Slot (T_Enum_Value)));
      Rule_Values;
      Text ("lw_fault_reason", Fault_Type);
      Fault (Heap_Too_Short, "heap_too_short");
      Fault (Heap_Truncated, "heap_truncated");
      Fault (Heap_Unknown_Lead, "heap_unknown_lead");
      Fault (Heap_Marker, "heap_marker");
      Fault (Heap_List_Lead, "heap_list_lead");
      Fault (Heap_Item_Tag, "heap_item_tag");
      Fault (Heap_Wide_Escape, "heap_wide_escape");
      Fault (Heap_Reference_Form, "heap_reference_form");
      Fault (Heap_Close_List, "heap_close_list");
      Fault (Heap_Close_Unopened, "heap_close_unopened");
      Fault (Heap_Close_Mismatch, "heap_close_mismatch");
      Fault (Nested_File_Refused, "nested_file_refused");
      Fault (Types_Undecoded, "types_undecoded");
      Fault (Reencode_Differs, "reencode_differs");
      Fault (Type_Map_Undecoded, "type_map_undecoded");
      Fault (Heap_Types_Undecoded, "heap_types_undecoded");
      Fault (Link_Undecoded, "link_undecoded");
      Fault (Link_Stopped, "link_stopped");
      Fault (Data_Space_No_Context, "data_space_no_context");
      Fault (Data_Space_Undecoded, "data_space_undecoded");
      Fault (Data_Space_Stopped, "data_space_stopped");
      Fault (Declared_Undecoded, "declared_undecoded");
      Fault (Heap_Length_Width, "heap_length_width");
      Text ("lw_link_slot", Slot_Type);
      Link_Slot (Basic_Name, "basic_name");
      Link_Slot (Basic_Path, "basic_path");
      Link_Slot (Path_Empty_Tail, "path_empty_tail");
      Link_Slot (Basic_Tail, "basic_tail");
      Link_Slot (Two_Word, "two_word");
      Link_Slot (Vi_Reference_Flag, "vi_reference_flag");
      Link_Slot (Vi_Reference, "vi_reference");
      Link_Slot (Typed_Tail, "typed_tail");
      Link_Slot (Offsets, "offsets");
      Link_Slot (Legacy_Offsets, "legacy_offsets");
      Link_Slot (Heap_Path, "heap_path");
      Link_Slot (Sub_Vi_Name, "sub_vi_name");
      Link_Slot (Flag, "flag");
      Link_Slot (Fixed_Skip, "fixed_skip");
      Link_Slot (Name_Slot, "name");
      Link_Slot (Path_Slot, "path");
      Link_Slot (Boolean_Slot, "boolean");
      Link_Slot (String_Slot, "string");
      Link_Slot (Count_Slot, "count");
      Link_Slot (Api_Cache_Head, "api_cache_head");
      Link_Slot (Api_Cache, "api_cache");
      Link_Slot (Heap_Api_Offsets, "heap_api_offsets");
      Link_Slot (File_Tail, "file_tail");
      Link_Slot (Assembly_Path, "assembly_path");
      Link_Slot (Assembly_Name, "assembly_name");
      Link_Slot (Function_Name, "function_name");
      Link_Slot (Type_Descriptor, "type_descriptor");
      Link_Slot (Top_Index, "top_index");
      Link_Slot (Member_Owners, "member_owners");
      Link_Slot (Member_Length, "member_length");
      Link_Slot (Member_Tag, "member_tag");
      Link_Slot (Member_Name, "member_name");
      Link_Slot (Guid, "guid");
      Text ("lw_type_map_flags", Flag_Type);
      Map_Flag (Stored_Value0, "stored_value0");
      Map_Flag (Front_Panel_Operation, "front_panel_operation");
      Map_Flag (Unstored3, "unstored3");
      Map_Flag (Chart_History, "chart_history");
      Map_Flag (Member3_Stored, "member3_stored");
      Map_Flag (Member2_Stored, "member2_stored");
      Map_Flag (First_Member_Skipped, "first_member_skipped");
      Map_Flag (Unstored10, "unstored10");
      Map_Flag (Unstored11, "unstored11");
      Map_Flag (Has_Save_Data, "has_save_data");
      for T in Catalogue_Table loop
         Counts (Slot (T)) := U32 (Count (T));
      end loop;
      Counts (Pool_Slot) := U32 (Used);
   end Fill;

end Lw.Catalogue;
