with Lw;      use Lw;
with Lw.Rows; use Lw.Rows;
with Lw.Store;
with Lw.Row_Places;
with Lw.Table_Rows; use Lw.Table_Rows;
with Interfaces.C;  use Interfaces.C;
with Lw.Declared_Decode; use Lw.Declared_Decode;
with Lw.Types;

package body Declared_Laws is

   Stage_Shift  : constant := 2 ** 8;
   Byte_Range   : constant := 2 ** 8;
   First_Printable : constant := 16#20#;
   Delete       : constant := 16#7f#;
   Word         : constant := 4;
   Span_Size    : constant := 8;
   Version_At   : constant := 4;
   Body_Table_At : constant := 26;
   Body_At      : constant := 28;
   Section_Size : constant := 32;
   Tag_Libn     : constant U32 := 16#4c49_424e#;
   Texts_Slot   : constant := 4;
   Rest_Slot    : constant := 7;

   type Stage is (Development, Alpha, Beta, Release);

   Stage_Byte : constant array (Stage) of U64 :=
     [Development => 16#20#, Alpha => 16#40#, Beta => 16#60#, Release => 16#80#];

   function Stage_Of (Version : U64) return U64 is ((Version / Stage_Shift) mod Byte_Range);

   function Offset (T : Table_Id; Slot : Natural) return U64 is (U64 (Lw.Row_Places.Places (T).Items (Slot).Offset));

   procedure Save_Stage_Named (C : in out Context) is
      N    : U32;
      Rows : constant Byte_View_Access := Raw_Rows (C.Document, T_Save_Record, N);
      V    : U64;
   begin
      for K in 1 .. U64 (N) loop
         V := Field_Value (Rows, (K - 1) * U64 (Lw.Store.Row_Size (T_Save_Record)) + Version_At, Word);
         if (for all S in Stage => Stage_Of (V) /= Stage_Byte (S)) then
            Fail (C, T_Save_Record, U32 (K - 1), "version " & Hex (V) & " has stage byte " & Hex (Stage_Of (V)));
         end if;
      end loop;
   end Save_Stage_Named;

   procedure Version_Stages (C : in out Context) is
      N    : U32;
      Rows : constant Byte_View_Access := Raw_Rows (C.Document, T_Version, N);
   begin
      for K in 1 .. U64 (N) loop
         Tally (C, Stage_Of (Field_Value (Rows, (K - 1) * U64 (Lw.Store.Row_Size (T_Version)) + Version_At, Word)));
      end loop;
   end Version_Stages;

   package Sections is new Rows_Of (Section_Row, T_Section);
   package Blocks is new Rows_Of (Text_Block_Row, T_Text_Block);
   package Texts is new Rows_Of (Text_Row, T_Text);
   package Files is new Rows_Of (File_Row, T_File);
   package Summaries is new Rows_Of (Summary_Row, T_Summary);

   Tag_Vins : constant String := "VINS";
   Kind_Lvin : constant String := "LVIN";
   Text_Slots_Form : constant := 6;

   function Open (D : Doc; Section : unsigned; Inner : access Doc) return Status with
     Import, Convention => C, External_Name => "lw_open";

   function Instance (S : Section_Row) return Boolean is (S.Tag = Fourcc (Tag_Vins) and then S.Body_Table = Code (T_File));

   procedure Vins_Directory (C : in out Context) is
      Ns, Nb, Nt : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      B          : constant Blocks.Row_Access := Blocks.Get (C, Nb);
      T          : constant Texts.Row_Access := Texts.Get (C, Nt);
      Directory  : U32 := None;
      Instances  : U32 := 0;
      K          : U32 := 0;
      Dir        : Text_Block_Row;
      Inner      : aliased Doc;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if Instance (S (I)) then
            Instances := Instances + 1;
         elsif S (I).Tag = Fourcc (Tag_Vins) and then Directory = None then
            Directory := U32 (I);
         end if;
      end loop;
      if Directory = None then
         if Instances /= 0 then
            Fail (C, T_Section, None, Img (U64 (Instances)) & " instances and no directory");
         end if;
         return;
      end if;
      if S (Row_Index (Directory)).Body_Table /= Code (T_Text_Block)
        or else B (Row_Index (S (Row_Index (Directory)).Head)).Form /= Text_Slots_Form
      then
         Fail (C, T_Section, Directory, "the directory is held in table "
               & Img (U64 (S (Row_Index (Directory)).Body_Table)));
         return;
      end if;
      Dir := B (Row_Index (S (Row_Index (Directory)).Head));
      if Dir.Texts_Count /= Instances then
         Fail (C, T_Text_Block, S (Row_Index (Directory)).Head, Img (U64 (Dir.Texts_Count)) & " names for "
               & Img (U64 (Instances)) & " instances");
      end if;
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         exit when K >= Dir.Texts_Count;
         if Instance (S (I)) then
            if Open (C.Document, unsigned (I), Inner'Access) = Ok then
               declare
                  Within : constant Context := (C with delta Document => Inner);
                  Nf, Nm : U32;
                  F      : constant Files.Row_Access := Files.Get (Within, Nf);
                  M      : constant Summaries.Row_Access := Summaries.Get (Within, Nm);
                  Name   : constant String := Text (C, T (Row_Index (Dir.Texts_First + K)).Content);
               begin
                  if Nf /= 0 and then F (0).Kind /= Fourcc (Kind_Lvin) then
                     Fail (C, T_Section, U32 (I), "an instance of kind " & Fourcc_Text (F (0).Kind));
                  end if;
                  if Nm /= 0 and then Name /= Text (Within, M (0).Name) then
                     Fail (C, T_Text, Dir.Texts_First + K, "the directory names " & Name & ", the instance "
                           & Text (Within, M (0).Name));
                  end if;
               end;
            end if;
            K := K + 1;
         end if;
      end loop;
   end Vins_Directory;

   package Numbers is new Rows_Of (Number_Block_Row, T_Number_Block);
   package Number_Records is new Rows_Of (Number_Record_Row, T_Number_Record);

   Tag_Bfal : constant String := "BFAL";

   procedure Bfal_Records_Framed (C : in out Context) is
      Ns, Nb, Nr : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      B          : constant Numbers.Row_Access := Numbers.Get (C, Nb);
      R          : constant Number_Records.Row_Access := Number_Records.Get (C, Nr);
      Block      : Number_Block_Row;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc (Tag_Bfal) then
            if S (I).Body_Table /= Code (T_Number_Block)
              or else B (Row_Index (S (I).Head)).Form /= U32 (Number_Form'Pos (Records_Form))
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := B (Row_Index (S (I).Head));
               if Block.Rest.Len /= 0 then
                  Fail (C, T_Number_Block, S (I).Head, Img (U64 (Block.Rest.Len)) & " bytes after"
                        & Img (U64 (Block.Records_Count)) & " records");
               end if;
               for K in Row_Index'Base (Block.Records_First) + 1
                 .. Row_Index'Base (Block.Records_First) + Row_Index'Base (Block.Records_Count) - 1
               loop
                  if R (K).Word < R (K - 1).Word then
                     Fail (C, T_Number_Record, U32 (K), "word" & Img (U64 (R (K).Word)) & " after"
                           & Img (U64 (R (K - 1).Word)));
                  end if;
               end loop;
            end if;
         end if;
      end loop;
   end Bfal_Records_Framed;

   package Codes is new Rows_Of (Code_Row, T_Code);
   package Code_Regions is new Rows_Of (Code_Region_Row, T_Code_Region);
   package Code_Imports is new Rows_Of (Code_Import_Row, T_Code_Import);
   package Code_Fixups is new Rows_Of (Code_Fixup_Row, T_Code_Fixup);

   Arch_I386   : constant String := "i386";
   Call_Kind   : constant := 2;
   Call_Opcode : constant := 16#e8#;

   function Is_Form (K : Code_Row; F : Code_Form) return Boolean is (K.Form = U32 (Code_Form'Pos (F)));

   package Store_Rows is new Rows_Of (Tag_Store_Row, T_Tag_Store);

   Tag_Hbuf : constant String := "HBUF";
   Tag_Fpts : constant String := "FPTS";

   procedure Hbuf_Texts (C : in out Context) is
      Ns, Nb : U32;
      S      : constant Sections.Row_Access := Sections.Get (C, Ns);
      B      : constant Blocks.Row_Access := Blocks.Get (C, Nb);
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc (Tag_Hbuf) then
            if S (I).Body_Table /= Code (T_Text_Block)
              or else B (Row_Index (S (I).Head)).Form /= U32 (Text_Form'Pos (Text_Counted_List))
            then
               Fail (C, T_Section, U32 (I), "held in table " & Img (U64 (S (I).Body_Table)));
            elsif B (Row_Index (S (I).Head)).Rest.Len /= 0 then
               Fail (C, T_Text_Block, S (I).Head, Img (U64 (B (Row_Index (S (I).Head)).Rest.Len)) & " bytes after the texts");
            end if;
         end if;
      end loop;
   end Hbuf_Texts;

   procedure Fpts_Tag_Stores (C : in out Context) is
      Ns, Nt : U32;
      S      : constant Sections.Row_Access := Sections.Get (C, Ns);
      T      : constant Store_Rows.Row_Access := Store_Rows.Get (C, Nt);
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc (Tag_Fpts) then
            if S (I).Body_Table /= Code (T_Tag_Store)
              or else T (Row_Index (S (I).Head)).Form /= U32 (Tag_Store_Form'Pos (Diagram_Tags))
            then
               Fail (C, T_Section, U32 (I), "held in table " & Img (U64 (S (I).Body_Table)));
            elsif T (Row_Index (S (I).Head)).Rest.Len /= 0 then
               Fail (C, T_Tag_Store, S (I).Head, Img (U64 (T (Row_Index (S (I).Head)).Rest.Len)) & " bytes after the tags");
            end if;
         end if;
      end loop;
   end Fpts_Tag_Stores;

   procedure Code_Forms (C : in out Context) is
      N : U32;
      K : constant Codes.Row_Access := Codes.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         Tally (C, U64 (K (I).Form));
      end loop;
   end Code_Forms;

   procedure Code_Image_Words (C : in out Context) is
      N : U32;
      K : constant Codes.Row_Access := Codes.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         if Is_Form (K (I), Image_Code) then
            Tally (C, U64 (K (I).Unknown16));
         end if;
      end loop;
   end Code_Image_Words;

   Arch_M386    : constant String := "m386";
   Narrow_Width : constant := 4;
   Wide_Width   : constant := 8;
   Entry_Len    : constant := 8;
   Half         : constant := 2;
   List_Close   : constant := 1;
   Page_Bytes   : constant := 16#1_0000#;
   Byte_Bits    : constant := 8;

   function Le (Bytes : String; First : Natural; Len : Natural) return U64 is
      V : U64 := 0;
   begin
      for I in reverse First .. First + Len - 1 loop
         V := V * 2 ** Byte_Bits + U64 (Character'Pos (Bytes (I)));
      end loop;
      return V;
   end Le;

   function Width_Of (K : Code_Row) return Natural is
     (if K.Architecture = Fourcc (Arch_I386) or else K.Architecture = Fourcc (Arch_M386) then Narrow_Width else Wide_Width);

   procedure Code_List_Entries (C : in out Context; K : Code_Row; I : Row_Index'Base; Start : U64) is
      Entries : constant String := Text (C, K.Entries);
      At_Byte : Natural := 0;
      Offset  : U64;
      Last    : Boolean;
   begin
      while At_Byte + Entry_Len <= Entries'Length loop
         Offset := Le (Entries, Entries'First + At_Byte, Word);
         Last := At_Byte + Entry_Len = Entries'Length;
         if Last /= (Offset = List_Close) then
            Fail (C, T_Code, U32 (I), "entry " & Img (U64 (At_Byte / Entry_Len)) & " has offset word " & Img (Offset));
         elsif not Last and then (Offset < Start or else Offset + Word > U64 (K.Table_At)) then
            Fail (C, T_Code, U32 (I), "entry " & Img (U64 (At_Byte / Entry_Len)) & " at " & Img (Offset)
                  & " outside the region from " & Img (Start) & " to " & Img (U64 (K.Table_At)));
         end if;
         At_Byte := At_Byte + Entry_Len;
      end loop;
   end Code_List_Entries;

   procedure Code_List_Pages (C : in out Context; K : Code_Row; I : Row_Index'Base; Start : U64; Region : String) is
      Pages   : constant String := Text (C, K.Pages);
      Width   : constant Natural := Width_Of (K);
      N       : constant U64 := Le (Pages, Pages'First, Half);
      At_Byte : Natural := Pages'First + Half;
      Count   : U64;
      Place   : U64;
      Value   : U64;
   begin
      for Page in 0 .. N - 1 loop
         Count := Le (Pages, At_Byte, Half);
         At_Byte := At_Byte + Half;
         for J in 1 .. Count loop
            Place := Page * Page_Bytes + Le (Pages, At_Byte, Half);
            At_Byte := At_Byte + Half;
            if Place < Start or else Place + U64 (Width) > U64 (K.Table_At) then
               Fail (C, T_Code, U32 (I), "page place " & Img (Place) & " outside the region from " & Img (Start) & " to "
                     & Img (U64 (K.Table_At)));
            else
               Value := Le (Region, Region'First + Natural (Place - Start), Width);
               if Value < Start or else Value >= U64 (K.Table_At) then
                  Fail (C, T_Code, U32 (I), "address " & Img (Value) & " at " & Img (Place) & " outside the region from "
                        & Img (Start) & " to " & Img (U64 (K.Table_At)));
               end if;
            end if;
         end loop;
      end loop;
   end Code_List_Pages;

   procedure Code_Lists_Framed (C : in out Context) is
      Nk, Nr : U32;
      K  : constant Codes.Row_Access := Codes.Get (C, Nk);
      Rs : constant Code_Regions.Row_Access := Code_Regions.Get (C, Nr);
      R  : Code_Region_Row;
   begin
      for I in 0 .. Row_Index'Base (Nk) - 1 loop
         if Is_Form (K (I), Lists_Code) then
            R := Rs (Row_Index'Base (K (I).Regions_First));
            if K (I).Unknown0 < R.Offset or else K (I).Unknown0 >= K (I).Table_At then
               Fail (C, T_Code, U32 (I), "unknown0 " & Img (U64 (K (I).Unknown0)) & " outside the region from "
                     & Img (U64 (R.Offset)) & " to " & Img (U64 (K (I).Table_At)));
            end if;
            Code_List_Entries (C, K (I), I, U64 (R.Offset));
            Code_List_Pages (C, K (I), I, U64 (R.Offset), Text (C, R.Bytes));
         end if;
      end loop;
   end Code_Lists_Framed;

   procedure Code_List_Heads (C : in out Context) is
      N : U32;
      K : constant Codes.Row_Access := Codes.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         if Is_Form (K (I), Lists_Code) then
            Tally (C, U64 (K (I).Unknown12));
         end if;
      end loop;
   end Code_List_Heads;

   procedure Code_List_Closings (C : in out Context) is
      N : U32;
      K : constant Codes.Row_Access := Codes.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         if Is_Form (K (I), Lists_Code) then
            declare
               Entries : constant String := Text (C, K (I).Entries);
            begin
               Tally (C, Le (Entries, Entries'Last - Word + 1, Word));
            end;
         end if;
      end loop;
   end Code_List_Closings;

   procedure Code_List_Trailers (C : in out Context) is
      N : U32;
      K : constant Codes.Row_Access := Codes.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         if Is_Form (K (I), Lists_Code) then
            Tally (C, U64 (K (I).Trailer_Fill) * 2 + U64 (K (I).Counted));
         end if;
      end loop;
   end Code_List_Trailers;

   procedure Fixups_In_Regions
     (C : in out Context; K : Code_Row; First : U32; Count : U32; Has_Bound : Boolean; Bound : U64)
   is
      Nr, Nf : U32;
      Rs     : constant Code_Regions.Row_Access := Code_Regions.Get (C, Nr);
      Fx     : constant Code_Fixups.Row_Access := Code_Fixups.Get (C, Nf);
      F      : Code_Fixup_Row;
      Len    : U64;
   begin
      for J in Row_Index'Base (First) .. Row_Index'Base (First) + Row_Index'Base (Count) - 1 loop
         F := Fx (J);
         if U32 (F.Region) >= K.Regions_Count then
            Fail (C, T_Code_Fixup, U32 (J), "region " & Img (U64 (F.Region)) & " of " & Img (U64 (K.Regions_Count)));
         else
            Len := U64 (Rs (Row_Index'Base (K.Regions_First) + Row_Index'Base (F.Region)).Bytes.Len);
            if U64 (F.Offset) >= Len then
               Fail (C, T_Code_Fixup, U32 (J), "offset " & Img (U64 (F.Offset)) & " past a region of " & Img (Len) & " bytes");
            end if;
         end if;
         if Has_Bound and then U64 (F.Addend) > Bound then
            Fail (C, T_Code_Fixup, U32 (J), "addend " & Img (U64 (F.Addend)) & " past a bound of " & Img (Bound) & " bytes");
         end if;
      end loop;
   end Fixups_In_Regions;

   procedure Code_Regions_Framed (C : in out Context) is
      Nk, Nr, Ni, Nt : U32;
      K  : constant Codes.Row_Access := Codes.Get (C, Nk);
      Rs : constant Code_Regions.Row_Access := Code_Regions.Get (C, Nr);
      Ims : constant Code_Imports.Row_Access := Code_Imports.Get (C, Ni);
      Ts : constant Texts.Row_Access := Texts.Get (C, Nt);
      R  : Code_Region_Row;
   begin
      for I in 0 .. Row_Index'Base (Nk) - 1 loop
         if Is_Form (K (I), Regions_Code) then
            R := Rs (Row_Index'Base (K (I).Regions_First));
            if K (I).Unknown0 < R.Offset or else K (I).Unknown0 >= K (I).Table_At then
               Fail (C, T_Code, U32 (I), "unknown0 " & Img (U64 (K (I).Unknown0)) & " outside the regions from "
                     & Img (U64 (R.Offset)) & " to " & Img (U64 (K (I).Table_At)));
            end if;
            for J in Row_Index'Base (K (I).Imports_First) .. Row_Index'Base (K (I).Imports_First)
              + Row_Index'Base (K (I).Imports_Count) - 1
            loop
               Fixups_In_Regions (C, K (I), Ims (J).Fixups_First, Ims (J).Fixups_Count, False, 0);
            end loop;
            for J in Row_Index'Base (K (I).Regions_First) .. Row_Index'Base (K (I).Regions_First)
              + Row_Index'Base (K (I).Regions_Count) - 1
            loop
               Fixups_In_Regions (C, K (I), Rs (J).Fixups_First, Rs (J).Fixups_Count, True,
                                  U64 (K (I).Table_At) - U64 (Rs (J).Offset));
            end loop;
            for J in Row_Index'Base (K (I).Texts_First) .. Row_Index'Base (K (I).Texts_First)
              + Row_Index'Base (K (I).Texts_Count) - 1
            loop
               declare
                  Bytes : constant String := Text (C, Ts (J).Content);
               begin
                  for B of Bytes loop
                     if Character'Pos (B) < First_Printable or else Character'Pos (B) >= Delete then
                        Fail (C, T_Text, U32 (J), "byte " & Img (U64 (Character'Pos (B))));
                        exit;
                     end if;
                  end loop;
               end;
            end loop;
         end if;
      end loop;
   end Code_Regions_Framed;

   procedure Code_Fixups_In_Their_Region (C : in out Context) is
      Nk, Nr : U32;
      K  : constant Codes.Row_Access := Codes.Get (C, Nk);
      Rs : constant Code_Regions.Row_Access := Code_Regions.Get (C, Nr);
   begin
      for I in 0 .. Row_Index'Base (Nk) - 1 loop
         if Is_Form (K (I), Regions_Code) then
            for J in Row_Index'Base (K (I).Regions_First) .. Row_Index'Base (K (I).Regions_First)
              + Row_Index'Base (K (I).Regions_Count) - 1
            loop
               Fixups_In_Regions (C, K (I), Rs (J).Fixups_First, Rs (J).Fixups_Count, True, U64 (Rs (J).Bytes.Len));
            end loop;
         end if;
      end loop;
   end Code_Fixups_In_Their_Region;

   procedure Calls_Follow_Opcode (C : in out Context; K : Code_Row; First : U32; Count : U32) is
      Nr, Nf : U32;
      Rs     : constant Code_Regions.Row_Access := Code_Regions.Get (C, Nr);
      Fx     : constant Code_Fixups.Row_Access := Code_Fixups.Get (C, Nf);
      F      : Code_Fixup_Row;
   begin
      for J in Row_Index'Base (First) .. Row_Index'Base (First) + Row_Index'Base (Count) - 1 loop
         F := Fx (J);
         if F.Kind = Call_Kind and then U32 (F.Region) < K.Regions_Count then
            declare
               Bytes : constant String :=
                 Text (C, Rs (Row_Index'Base (K.Regions_First) + Row_Index'Base (F.Region)).Bytes);
            begin
               if F.Offset = 0 or else U64 (F.Offset) > U64 (Bytes'Length)
                 or else Character'Pos (Bytes (Bytes'First + Natural (F.Offset) - 1)) /= Call_Opcode
               then
                  Fail (C, T_Code_Fixup, U32 (J), "kind " & Img (U64 (F.Kind)) & " at offset " & Img (U64 (F.Offset))
                        & " not after byte 0xe8");
               end if;
            end;
         end if;
      end loop;
   end Calls_Follow_Opcode;

   procedure Code_Call_Fixups (C : in out Context) is
      Nk, Nr, Ni : U32;
      K  : constant Codes.Row_Access := Codes.Get (C, Nk);
      Rs : constant Code_Regions.Row_Access := Code_Regions.Get (C, Nr);
      Ims : constant Code_Imports.Row_Access := Code_Imports.Get (C, Ni);
   begin
      for I in 0 .. Row_Index'Base (Nk) - 1 loop
         if Is_Form (K (I), Regions_Code) and then K (I).Architecture = Fourcc (Arch_I386) then
            for J in Row_Index'Base (K (I).Imports_First) .. Row_Index'Base (K (I).Imports_First)
              + Row_Index'Base (K (I).Imports_Count) - 1
            loop
               Calls_Follow_Opcode (C, K (I), Ims (J).Fixups_First, Ims (J).Fixups_Count);
            end loop;
            for J in Row_Index'Base (K (I).Regions_First) .. Row_Index'Base (K (I).Regions_First)
              + Row_Index'Base (K (I).Regions_Count) - 1
            loop
               Calls_Follow_Opcode (C, K (I), Rs (J).Fixups_First, Rs (J).Fixups_Count);
            end loop;
         end if;
      end loop;
   end Code_Call_Fixups;

   procedure Code_Fixup_Kinds (C : in out Context) is
      N  : U32;
      Fx : constant Code_Fixups.Row_Access := Code_Fixups.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         Tally (C, U64 (Fx (I).Kind));
      end loop;
   end Code_Fixup_Kinds;

   Tag_Gcdi : constant String := "GCDI";

   procedure Gcdi_Scopes_Nest (C : in out Context) is
      Ns, Nb, Nr : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      B          : constant Numbers.Row_Access := Numbers.Get (C, Nb);
      R          : constant Number_Records.Row_Access := Number_Records.Get (C, Nr);
      Block      : Number_Block_Row;
      Depth      : U64;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc (Tag_Gcdi) then
            if S (I).Body_Table /= Code (T_Number_Block)
              or else B (Row_Index (S (I).Head)).Form /= U32 (Number_Form'Pos (Scopes_Form))
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := B (Row_Index (S (I).Head));
               if Block.Rest.Len /= 0 then
                  Fail (C, T_Number_Block, S (I).Head, Img (U64 (Block.Rest.Len)) & " bytes after"
                        & Img (U64 (Block.Records_Count)) & " records");
               end if;
               Depth := 0;
               for K in Row_Index'Base (Block.Records_First)
                 .. Row_Index'Base (Block.Records_First) + Row_Index'Base (Block.Records_Count) - 1
               loop
                  if R (K).Byte = Scope_Lead'Pos (Open_Lead) then
                     Depth := Depth + 1;
                  elsif R (K).Byte = Scope_Lead'Pos (Close_Lead) then
                     if Depth = 0 then
                        Fail (C, T_Number_Record, U32 (K), "a close with no scope open");
                        exit;
                     end if;
                     Depth := Depth - 1;
                  end if;
               end loop;
               if Depth /= 0 then
                  Fail (C, T_Number_Block, S (I).Head, Img (Depth) & " scopes left open");
               end if;
            end if;
         end if;
      end loop;
   end Gcdi_Scopes_Nest;

   package Digests is new Rows_Of (Digest_Row, T_Digest);
   package Save_Records is new Rows_Of (Save_Record_Row, T_Save_Record);

   type Digest_Bytes is array (1 .. 16) of U8;

   type Span_List is array (Positive range <>) of Span;

   Md5_Of_Nothing : constant Digest_Bytes :=
     [16#d4#, 16#1d#, 16#8c#, 16#d9#, 16#8f#, 16#00#, 16#b2#, 16#04#, 16#e9#, 16#80#, 16#09#, 16#98#, 16#ec#, 16#f8#,
      16#42#, 16#7e#];

   function Is_Nothing (C : Context; Content : Span) return Boolean is
      Bytes : constant String := Text (C, Content);
   begin
      return Bytes'Length = Digest_Bytes'Length
        and then (for all K in Digest_Bytes'Range => U8 (Character'Pos (Bytes (Bytes'First + K - 1))) = Md5_Of_Nothing (K));
   end Is_Nothing;

   procedure First_Digests_Of_Nothing (C : in out Context) is
      Ns, Nd, Nv : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      D          : constant Digests.Row_Access := Digests.Get (C, Nd);
      V          : constant Save_Records.Row_Access := Save_Records.Get (C, Nv);
   begin
      for I in 0 .. Row_Index'Base (Nd) - 1 loop
         if Is_Nothing (C, D (I).Digest) then
            Tally (C, U64 (S (Row_Index (D (I).Section)).Tag));
         end if;
      end loop;
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         if Is_Nothing (C, V (I).Digest96) then
            Tally (C, U64 (S (Row_Index (V (I).Section)).Tag));
         end if;
      end loop;
   end First_Digests_Of_Nothing;

   package Metafile_Records is new Rows_Of (Metafile_Record_Row, T_Metafile_Record);

   Emr_Bit_Blt        : constant := 76;
   Emr_Stretch_Dibits : constant := 81;
   Bitmap_Header_Len  : constant := 40;
   Byte_Size          : constant := 256;

   function Little_Word (Bytes : String) return U64 is
     (U64 (Character'Pos (Bytes (Bytes'First))) + U64 (Character'Pos (Bytes (Bytes'First + 1))) * Byte_Size
      + U64 (Character'Pos (Bytes (Bytes'First + 2))) * Byte_Size ** 2
      + U64 (Character'Pos (Bytes (Bytes'First + 3))) * Byte_Size ** 3)
   with Pre => Bytes'Length >= Word;

   procedure Metafile_Bitmaps_Framed (C : in out Context) is
      N : U32;
      M : constant Metafile_Records.Row_Access := Metafile_Records.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         if M (I).Type_Of = Emr_Bit_Blt or else M (I).Type_Of = Emr_Stretch_Dibits then
            if M (I).Words_Count = 0 or else M (I).Parameters.Len /= 0 then
               Fail (C, T_Metafile_Record, U32 (I), "type " & Img (U64 (M (I).Type_Of)) & " not framed");
            else
               Tally (C, U64 (M (I).Type_Of));
               declare
                  Info : constant String := Text (C, M (I).Bitmap_Info);
               begin
                  if Info'Length /= 0 and then (Info'Length < Word or else Little_Word (Info) /= Bitmap_Header_Len) then
                     Fail (C, T_Metafile_Record, U32 (I), "bitmap info of " & Img (U64 (Info'Length))
                           & " bytes not led by the word 40");
                  end if;
               end;
            end if;
         end if;
      end loop;
   end Metafile_Bitmaps_Framed;

   Emr_Comment   : constant := 70;
   Comment_Words : constant := 7;
   Wmf_Head      : constant String := Character'Val (1) & Character'Val (0) & Character'Val (9) & Character'Val (0);
   Wmf_End       : constant String :=
     Character'Val (3) & Character'Val (0) & Character'Val (0) & Character'Val (0) & Character'Val (0)
     & Character'Val (0);

   procedure Metafile_Comments_Framed (C : in out Context) is
      N : U32;
      M : constant Metafile_Records.Row_Access := Metafile_Records.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         if M (I).Type_Of = Emr_Comment then
            declare
               Pad : constant String := Text (C, M (I).Parameters);
            begin
               if M (I).Words_Count /= Comment_Words or else Pad'Length >= Word
                 or else (for some Ch of Pad => Character'Pos (Ch) /= 0)
               then
                  Fail (C, T_Metafile_Record, U32 (I), "type " & Img (U64 (M (I).Type_Of)) & " not framed");
               else
                  Tally (C, U64 (M (I).Type_Of));
                  declare
                     W : constant String := Text (C, M (I).Windows_Metafile);
                  begin
                     if W'Length < Wmf_Head'Length + Wmf_End'Length
                       or else W (W'First .. W'First + Wmf_Head'Length - 1) /= Wmf_Head
                       or else W (W'Last - Wmf_End'Length + 1 .. W'Last) /= Wmf_End
                     then
                        Fail (C, T_Metafile_Record, U32 (I), "a Windows metafile of " & Img (U64 (W'Length))
                              & " bytes without its header or end record");
                     end if;
                  end;
               end if;
            end;
         end if;
      end loop;
   end Metafile_Comments_Framed;

   procedure Text_Record_Words (C : in out Context) is
   begin
      Tally_Fields (C, T_Text_Record, "unknown0,unknown44,unknown52,unknown56,unknown60,unknown64,unknown68");
   end Text_Record_Words;

   procedure Print_Words (C : in out Context) is
   begin
      Tally_Fields
        (C, T_Print, "unknown4,unknown8,unknown12,unknown36,unknown40,unknown44,unknown76,unknown80,unknown84,unknown88,unknown108");
   end Print_Words;

   procedure History_Words (C : in out Context) is
   begin
      Tally_Fields (C, T_History, "unknown16,unknown36");
   end History_Words;

   procedure Save_Record_Words (C : in out Context) is
      Nv : U32;
      V  : constant Save_Records.Row_Access := Save_Records.Get (C, Nv);
   begin
      Tally_Fields (C, T_Save_Record, "unknown40,unknown48");
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         if V (I).Unknown44 /= V (I).Unknown40 then
            Fail (C, T_Save_Record, U32 (I), "unknown44 " & Hex (U64 (V (I).Unknown44)) & " after unknown40 "
                  & Hex (U64 (V (I).Unknown40)));
         end if;
      end loop;
   end Save_Record_Words;

   Guid_Len             : constant := 16;
   Guid_Variant_Byte    : constant := 8;
   Guid_Little_Byte     : constant := 7;
   Guid_Big_Byte        : constant := 6;
   Guid_Variant_Divisor : constant := 64;
   Guid_Variant         : constant := 2;
   Guid_Version_Divisor : constant := 16;
   Guid_Random_Version  : constant := 4;

   type Guid_Kind is (Zero_Guid, Little_Endian_Version_4, Big_Endian_Version_4, Other_Guid);

   function Is_Zero (Bytes : String) return Boolean is (for all B of Bytes => Character'Pos (B) = 0);

   function Kind_Of (Bytes : String) return Guid_Kind is
     (if Is_Zero (Bytes) then Zero_Guid
      elsif Character'Pos (Bytes (Bytes'First + Guid_Variant_Byte)) / Guid_Variant_Divisor /= Guid_Variant then Other_Guid
      elsif Character'Pos (Bytes (Bytes'First + Guid_Little_Byte)) / Guid_Version_Divisor = Guid_Random_Version
      then Little_Endian_Version_4
      elsif Character'Pos (Bytes (Bytes'First + Guid_Big_Byte)) / Guid_Version_Divisor = Guid_Random_Version
      then Big_Endian_Version_4
      else Other_Guid)
   with Pre => Bytes'Length = Guid_Len;

   procedure Save_Record_Tails (C : in out Context) is
      Nv : U32;
      V  : constant Save_Records.Row_Access := Save_Records.Get (C, Nv);
   begin
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         Tally (C, U64 (V (I).Tail_Form));
      end loop;
   end Save_Record_Tails;

   procedure Save_Record_Guids (C : in out Context) is
      Nv : U32;
      V  : constant Save_Records.Row_Access := Save_Records.Get (C, Nv);
   begin
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         for G of Span_List'(V (I).Unknown52, V (I).Unknown80, V (I).Unknown120) loop
            if G.Len = Guid_Len then
               Tally (C, Guid_Kind'Pos (Kind_Of (Text (C, G))));
            end if;
         end loop;
      end loop;
   end Save_Record_Guids;

   type Digest_Kind is (Of_Nothing, Zero_Digest, Other_Digest);

   procedure Save_Record_Digests (C : in out Context) is
      Nv : U32;
      V  : constant Save_Records.Row_Access := Save_Records.Get (C, Nv);
   begin
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         if V (I).Digest144.Len /= 0 then
            Tally (C, Digest_Kind'Pos (if Is_Nothing (C, V (I).Digest144) then Of_Nothing
                                       elsif Is_Zero (Text (C, V (I).Digest144)) then Zero_Digest else Other_Digest));
         end if;
      end loop;
   end Save_Record_Digests;

   procedure Save_Record_Tail_Words (C : in out Context) is
   begin
      Tally_Fields (C, T_Save_Record, "unknown112,unknown116,unknown136,unknown140");
   end Save_Record_Tail_Words;

   package Images is new Rows_Of (Image_Row, T_Image);
   package Coverages is new Rows_Of (Coverage_Row, T_Coverage);

   Image_Length12_From : constant := 16;
   Image_Length18_From : constant := 22;

   procedure Image_Lengths_Follow (C : in out Context) is
      Nm, Nc : U32;
      M      : constant Images.Row_Access := Images.Get (C, Nm);
      Cov    : constant Coverages.Row_Access := Coverages.Get (C, Nc);
      Bytes  : U64;
   begin
      for I in 0 .. Row_Index'Base (Nm) - 1 loop
         if M (I).Form /= U32 (Image_Form'Pos (Header_Form)) then
            Bytes := U64 (Cov (Row_Index (M (I).Section)).Bytes);
            if U64 (M (I).Length12) + Image_Length12_From /= Bytes
              or else U64 (M (I).Length18) + Image_Length18_From /= Bytes
            then
               Fail (C, T_Image, U32 (I), "lengths" & Img (U64 (M (I).Length12)) & " and" & Img (U64 (M (I).Length18))
                     & " in a body of" & Img (Bytes) & " bytes");
            end if;
         end if;
      end loop;
   end Image_Lengths_Follow;

   procedure Image_Words (C : in out Context) is
   begin
      Tally_Fields (C, T_Image, "unknown16,unknown40,unknown44,unknown46");
   end Image_Words;

   package Word_Rows is new Rows_Of (Word_Row, T_Word);

   package Metafiles is new Rows_Of (Metafile_Row, T_Metafile);

   Emr_End                : constant := 14;
   Emr_Create_Pen         : constant := 38;
   Emr_Create_Palette     : constant := 49;
   Emr_Select_Clip_Region : constant := 75;
   Emr_Record_Head        : constant := 8;
   Palette_Version        : constant := 16#300#;
   Half_Range             : constant := 2 ** 16;
   End_Entries_At         : constant := 16;
   Region_Header          : constant := 32;
   Region_Rectangle       : constant := 16;

   type Agreement is (Other_Type, Agrees, Disagrees);

   function Metafile_Words_Agree (Kind : U32; W : Word_Rows.Row_Access; First, N : Row_Index'Base) return Agreement is
      function V (K : Row_Index'Base) return U64 is (U64 (W (First + K).Value));
      function Of_Bool (B : Boolean) return Agreement is (if B then Agrees else Disagrees);
   begin
      case Kind is
         when 9 | 10 | 11 => return Of_Bool (N = 2);
         when 17 | 18 | 19 | 20 | 24 | 25 | 37 | 48 => return Of_Bool (N = 1);
         when Emr_Create_Pen => return Of_Bool (N = 5);
         when Emr_Create_Palette =>
            return Of_Bool (N >= 2 and then V (1) mod Half_Range = Palette_Version
                            and then U64 (N) = 2 + V (1) / Half_Range);
         when Emr_End =>
            return Of_Bool (N >= 3 and then V (1) = End_Entries_At and then U64 (N) = 3 + V (0)
                            and then V (N - 1) = Emr_Record_Head + U64 (N) * Word);
         when Emr_Select_Clip_Region =>
            return Of_Bool (N >= 2 and then V (0) = U64 (N - 2) * Word
                            and then (V (0) = 0 or else (N >= 2 + Region_Header / Word and then V (2) = Region_Header
                                                         and then V (0) = Region_Header + V (4) * Region_Rectangle)));
         when others => return Other_Type;
      end case;
   end Metafile_Words_Agree;

   procedure Metafile_Records_In_Words (C : in out Context) is
      Nm, Nr, Nw : U32;
      M          : constant Metafiles.Row_Access := Metafiles.Get (C, Nm);
      X          : constant Metafile_Records.Row_Access := Metafile_Records.Get (C, Nr);
      W          : constant Word_Rows.Row_Access := Word_Rows.Get (C, Nw);
      Agree      : Agreement;
   begin
      for J in 0 .. Row_Index'Base (Nm) - 1 loop
         for I in Row_Index'Base (M (J).Records_First) .. Row_Index'Base (M (J).Records_First + M (J).Records_Count) - 1
         loop
            Agree := Metafile_Words_Agree (X (I).Type_Of, W, Row_Index'Base (X (I).Words_First),
                                           Row_Index'Base (X (I).Words_Count));
            if Agree = Disagrees or else (Agree = Agrees and then X (I).Parameters.Len /= 0) then
               Fail (C, T_Metafile_Record, U32 (I), "type " & Img (U64 (X (I).Type_Of)) & " not read as words");
            elsif Agree = Agrees then
               if X (I).Type_Of = Emr_End and then W (Row_Index'Base (X (I).Words_First)).Value /= M (J).Palette_Entries
               then
                  Fail (C, T_Metafile_Record, U32 (I), "an end record of "
                        & Img (U64 (W (Row_Index'Base (X (I).Words_First)).Value)) & " palette entries in a metafile of "
                        & Img (U64 (M (J).Palette_Entries)));
               end if;
               Tally (C, U64 (X (I).Type_Of));
            end if;
         end loop;
      end loop;
   end Metafile_Records_In_Words;

   Gcpr_Zeros : constant := 13;
   Flag_Other : constant := 2;

   procedure Small_Sections_Hold (C : in out Context) is
      Ns, Nb, Nt, Nw : U32;
      S              : constant Sections.Row_Access := Sections.Get (C, Ns);
      B              : constant Numbers.Row_Access := Numbers.Get (C, Nb);
      T              : constant Blocks.Row_Access := Blocks.Get (C, Nt);
      W              : constant Word_Rows.Row_Access := Word_Rows.Get (C, Nw);
      Tag            : U32;
      Held           : Boolean;
      Block          : Number_Block_Row;

      function One_Word (Want : U32) return Boolean is
        (Block.Form = U32 (Number_Form'Pos (Little_Words_Form)) and then Block.Words_Count = 1
         and then W (Row_Index (Block.Words_First)).Value = Want);
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         Tag := S (I).Tag;
         if Tag = Fourcc ("HLPX") or else Tag = Fourcc ("HLPU") or else Tag = Fourcc ("PALM")
           or else Tag = Fourcc ("GCPR") or else Tag = Fourcc ("FLAG") or else Tag = Fourcc ("HLPW")
         then
            Tally (C, U64 (Tag));
            if Tag = Fourcc ("HLPW") then
               Held := S (I).Body_Table = Code (T_Text_Block)
                 and then T (Row_Index (S (I).Head)).Form = U32 (Text_Form'Pos (Text_Counted))
                 and then T (Row_Index (S (I).Head)).Rest.Len = 0;
            elsif S (I).Body_Table /= Code (T_Number_Block) then
               Held := False;
            else
               Block := B (Row_Index (S (I).Head));
               Held := Block.Rest.Len = 0
                 and then (if Tag = Fourcc ("GCPR") then
                             Block.Form = U32 (Number_Form'Pos (Zeros_Form)) and then Block.Value = Gcpr_Zeros
                           elsif Tag = Fourcc ("FLAG") then
                             Block.Form = U32 (Number_Form'Pos (Bytes_Form)) and then Block.Words_Count = 1
                             and then W (Row_Index (Block.Words_First)).Value in 0 | Flag_Other
                           elsif Tag = Fourcc ("PALM") then One_Word (0)
                           else One_Word (1));
            end if;
            if not Held then
               Fail (C, T_Section, U32 (I), "a " & Fourcc_Text (Tag) & " section in table"
                     & Img (U64 (S (I).Body_Table)) & " that does not hold what the law states");
            end if;
         end if;
      end loop;
   end Small_Sections_Hold;

   package Link_Parts is new Rows_Of (Link_Part_Row, T_Link_Part);

   type Stepped_Slot is
     (Path_Empty_Tail, Basic_Tail, Vi_Reference, Typed_Tail, Fixed_Skip, Api_Cache_Head, Api_Cache, File_Tail);

   Stepped_Value : constant array (Stepped_Slot) of U16 :=
     [Path_Empty_Tail => 2, Basic_Tail => 3, Vi_Reference => 6, Typed_Tail => 7, Fixed_Skip => 13,
      Api_Cache_Head => 19, Api_Cache => 20, File_Tail => 22];

   Guid_Slot : constant U16 := 32;

   procedure Link_Words_By_Slot (C : in out Context) is
      N : U32;
      P : constant Link_Parts.Row_Access := Link_Parts.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         if (for some S of Stepped_Value => S = P (I).Slot) then
            Tally (C, U64 (P (I).Slot));
         end if;
      end loop;
   end Link_Words_By_Slot;

   Guid_Groups : constant array (1 .. 5) of Natural := [8, 4, 4, 4, 12];

   function Is_Guid (T : String) return Boolean is
      At_Char : Natural := T'First;
   begin
      for G in Guid_Groups'Range loop
         if G /= Guid_Groups'First then
            if At_Char > T'Last or else T (At_Char) /= '-' then
               return False;
            end if;
            At_Char := At_Char + 1;
         end if;
         for K in 1 .. Guid_Groups (G) loop
            if At_Char > T'Last or else T (At_Char) not in '0' .. '9' | 'a' .. 'f' then
               return False;
            end if;
            At_Char := At_Char + 1;
         end loop;
      end loop;
      return At_Char = T'Last + 1;
   end Is_Guid;

   procedure Link_Guids (C : in out Context) is
      N : U32;
      P : constant Link_Parts.Row_Access := Link_Parts.Get (C, N);
   begin
      for I in 0 .. Row_Index'Base (N) - 1 loop
         if P (I).Slot = Guid_Slot then
            if not Is_Guid (Text (C, P (I).Content)) then
               Fail (C, T_Link_Part, U32 (I), "a guid of" & P (I).Content.Len'Image
                     & " bytes that is not lowercase hexadecimal groups of 8, 4, 4, 4 and 12");
            end if;
            Tally (C, U64 (P (I).Slot));
         end if;
      end loop;
   end Link_Guids;

   procedure Path_Sections (C : in out Context) is
      Ns, Nt : U32;
      S      : constant Sections.Row_Access := Sections.Get (C, Ns);
      T      : constant Blocks.Row_Access := Blocks.Get (C, Nt);
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("PATH") then
            if S (I).Body_Table /= Code (T_Text_Block)
              or else T (Row_Index (S (I).Head)).Form /= U32 (Text_Form'Pos (Text_Path))
              or else T (Row_Index (S (I).Head)).Rest.Len /= 0
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Tally (C, U64 (T (Row_Index (S (I).Head)).Value));
            end if;
         end if;
      end loop;
   end Path_Sections;

   Run_Time_Menu : constant String := ".rtm";

   procedure Rtmp_Paths (C : in out Context) is
      Ns, Nt, Nx : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      T          : constant Blocks.Row_Access := Blocks.Get (C, Nt);
      X          : constant Texts.Row_Access := Texts.Get (C, Nx);
      Block      : Text_Block_Row;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("RTMP") then
            if S (I).Body_Table /= Code (T_Text_Block)
              or else T (Row_Index (S (I).Head)).Form /= U32 (Text_Form'Pos (Text_Path))
              or else T (Row_Index (S (I).Head)).Rest.Len /= 0 or else T (Row_Index (S (I).Head)).Texts_Count = 0
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := T (Row_Index (S (I).Head));
               declare
                  Last : constant String :=
                    Text (C, X (Row_Index'Base (Block.Texts_First) + Row_Index'Base (Block.Texts_Count) - 1).Content);
               begin
                  if Last'Length < Run_Time_Menu'Length
                    or else Last (Last'Last - Run_Time_Menu'Length + 1 .. Last'Last) /= Run_Time_Menu
                  then
                     Fail (C, T_Section, U32 (I), "a path to " & Last);
                  end if;
               end;
               Tally (C, U64 (Block.Value));
            end if;
         end if;
      end loop;
   end Rtmp_Paths;

   procedure String_List_Sections (C : in out Context) is
      Ns, Nt, Nx : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      T          : constant Blocks.Row_Access := Blocks.Get (C, Nt);
      X          : constant Texts.Row_Access := Texts.Get (C, Nx);
      Block      : Text_Block_Row;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("STR#") then
            if S (I).Body_Table /= Code (T_Text_Block)
              or else T (Row_Index (S (I).Head)).Form /= U32 (Text_Form'Pos (Text_Short_List))
              or else T (Row_Index (S (I).Head)).Rest.Len /= 0
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := T (Row_Index (S (I).Head));
               for K in Row_Index'Base (Block.Texts_First) .. Row_Index'Base (Block.Texts_First)
                 + Row_Index'Base (Block.Texts_Count) - 1
               loop
                  Tally (C, (if X (K).Content.Len /= 0 then 1 else 0));
               end loop;
            end if;
         end if;
      end loop;
   end String_List_Sections;

   procedure Gtmi_Pairs (C : in out Context) is
      Ns, Nb, Nw : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      B          : constant Numbers.Row_Access := Numbers.Get (C, Nb);
      W          : constant Word_Rows.Row_Access := Word_Rows.Get (C, Nw);
      Block      : Number_Block_Row;
      First      : Row_Index'Base;
      K          : Row_Index'Base;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("GTMI") then
            if S (I).Body_Table /= Code (T_Number_Block) or else B (Row_Index (S (I).Head)).Rest.Len /= 0
              or else B (Row_Index (S (I).Head)).Words_Count = 0
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := B (Row_Index (S (I).Head));
               First := Row_Index'Base (Block.Words_First);
               if U64 (Block.Words_Count) /= 1 + 2 * U64 (W (First).Value) then
                  Fail (C, T_Section, U32 (I), "a count of" & Img (U64 (W (First).Value)) & " in"
                        & Img (U64 (Block.Words_Count)) & " words");
               else
                  K := 3;
                  while K < Row_Index'Base (Block.Words_Count) loop
                     if W (First + K).Value <= W (First + K - 2).Value then
                        Fail (C, T_Section, U32 (I), "pair" & Img (U64 (K / 2)) & " does not rise");
                     end if;
                     K := K + 2;
                  end loop;
                  Tally (C, U64 (W (First).Value));
               end if;
            end if;
         end if;
      end loop;
   end Gtmi_Pairs;

   Hbin_Lead  : constant := 1;
   Hbin_Head  : constant := 2;
   Hbin_Entry : constant := 5;

   procedure Hbin_Entries (C : in out Context) is
      Ns, Nb, Nw : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      B          : constant Numbers.Row_Access := Numbers.Get (C, Nb);
      W          : constant Word_Rows.Row_Access := Word_Rows.Get (C, Nw);
      Block      : Number_Block_Row;
      First      : Row_Index'Base;
      Buffered   : Boolean := False;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         Buffered := Buffered or else S (I).Tag = Fourcc ("HBUF");
      end loop;
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("HBIN") then
            if S (I).Body_Table /= Code (T_Number_Block) or else B (Row_Index (S (I).Head)).Rest.Len /= 0
              or else B (Row_Index (S (I).Head)).Words_Count < Hbin_Head
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := B (Row_Index (S (I).Head));
               First := Row_Index'Base (Block.Words_First);
               if W (First).Value /= Hbin_Lead
                 or else U64 (Block.Words_Count) /= Hbin_Head + Hbin_Entry * U64 (W (First + 1).Value)
               then
                  Fail (C, T_Section, U32 (I), "values" & Img (U64 (W (First).Value)) & " and"
                        & Img (U64 (W (First + 1).Value)) & " in" & Img (U64 (Block.Words_Count)) & " words");
               end if;
               if not Buffered then
                  Fail (C, T_Section, U32 (I), "no HBUF section beside it");
               end if;
               Tally (C, U64 (W (First + 1).Value));
            end if;
         end if;
      end loop;
   end Hbin_Entries;

   Vims_None : constant := 16#ffff#;
   Vims_Head : constant := 3;

   procedure Vims_Pairs (C : in out Context) is
      Ns, Nb, Nw : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      B          : constant Numbers.Row_Access := Numbers.Get (C, Nb);
      W          : constant Word_Rows.Row_Access := Word_Rows.Get (C, Nw);
      Block      : Number_Block_Row;
      First      : Row_Index'Base;
      K          : Row_Index'Base;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("VIMS") then
            if S (I).Body_Table /= Code (T_Number_Block) or else B (Row_Index (S (I).Head)).Rest.Len /= 0
              or else B (Row_Index (S (I).Head)).Words_Count < Vims_Head
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := B (Row_Index (S (I).Head));
               First := Row_Index'Base (Block.Words_First);
               if W (First).Value /= Vims_None or else W (First + 1).Value /= 0
                 or else U64 (Block.Words_Count) /= Vims_Head + 2 * U64 (W (First + 2).Value)
               then
                  Fail (C, T_Section, U32 (I), "values" & Img (U64 (W (First).Value)) & Img (U64 (W (First + 1).Value))
                        & Img (U64 (W (First + 2).Value)) & " in" & Img (U64 (Block.Words_Count)) & " halves");
               else
                  K := Vims_Head;
                  while K < Row_Index'Base (Block.Words_Count) loop
                     if (W (First + K).Value = Vims_None) = (W (First + K + 1).Value = Vims_None) then
                        Fail (C, T_Section, U32 (I), "pair" & Img (U64 ((K - Vims_Head) / 2)) & " of"
                              & Img (U64 (W (First + K).Value)) & " and" & Img (U64 (W (First + K + 1).Value)));
                     end if;
                     K := K + 2;
                  end loop;
                  Tally (C, U64 (W (First + 2).Value));
               end if;
            end if;
         end if;
      end loop;
   end Vims_Pairs;

   package Directories is new Rows_Of (Directory_Row, T_Directory);
   package Directory_Entries is new Rows_Of (Directory_Entry_Row, T_Directory_Entry);
   package Version_Rows is new Rows_Of (Version_Row, T_Version);

   Directory_Version : constant := 2;
   Major_Shift       : constant := 2 ** 24;

   function Member_Of (S : Sections.Row_Access; Ns : U32; Id : U32) return Row_Index'Base is
   begin
      for J in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (J).Tag = Fourcc ("UCRF") and then U32'Mod (S (J).Id) = Id then
            return J;
         end if;
      end loop;
      return -1;
   end Member_Of;

   procedure Member_Matches (C : in out Context; Section : Row_Index'Base; Row : U32; Ent : Directory_Entry_Row) is
      Inner : aliased Doc;
   begin
      if Open (C.Document, unsigned (Section), Inner'Access) /= Ok then
         return;
      end if;
      declare
         Within     : constant Context := (C with delta Document => Inner);
         Nf, Nm, Nv : U32;
         F          : constant Files.Row_Access := Files.Get (Within, Nf);
         Sm         : constant Summaries.Row_Access := Summaries.Get (Within, Nm);
         V          : constant Version_Rows.Row_Access := Version_Rows.Get (Within, Nv);
      begin
         if Nf /= 0 and then F (0).Kind /= Ent.Kind then
            Fail (C, T_Directory_Entry, Row, "kind " & Fourcc_Text (Ent.Kind) & ", the member's "
                  & Fourcc_Text (F (0).Kind));
         end if;
         if Nm = 0 or else Sm (0).Version >= Nv then
            Fail (C, T_Directory_Entry, Row, "a member without a version");
         elsif V (Row_Index (Sm (0).Version)).Version / Major_Shift /= Ent.Version / Major_Shift then
            Fail (C, T_Directory_Entry, Row, "version " & Hex (U64 (Ent.Version)) & ", the member's "
                  & Hex (U64 (V (Row_Index (Sm (0).Version)).Version)));
         end if;
      end;
   end Member_Matches;

   procedure Directory_Members (C : in out Context) is
      Ns, Nd, Ne : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      D          : constant Directories.Row_Access := Directories.Get (C, Nd);
      E          : constant Directory_Entries.Row_Access := Directory_Entries.Get (C, Ne);
      Members    : U32 := 0;
      Dir        : Directory_Row;
      Ent        : Directory_Entry_Row;
      M          : Row_Index'Base;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("UCRF") then
            Members := Members + 1;
         end if;
      end loop;
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("ADir") and then S (I).Body_Table /= Code (T_Directory) then
            Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
         elsif S (I).Tag = Fourcc ("ADir") then
            Dir := D (Row_Index (S (I).Head));
            if Dir.Version /= Directory_Version or else Dir.Unknown0 /= 0 or else Dir.Unknown12 /= 0
              or else Dir.Unknown16 /= 0
            then
               Fail (C, T_Directory, S (I).Head, "version" & Img (U64 (Dir.Version)) & ", words"
                     & Img (U64 (Dir.Unknown0)) & Img (U64 (Dir.Unknown12)) & Img (U64 (Dir.Unknown16)));
            end if;
            if Dir.Entries_Count /= Members then
               Fail (C, T_Directory, S (I).Head, Img (U64 (Dir.Entries_Count)) & " entries for" & Img (U64 (Members))
                     & " UCRF sections");
            end if;
            for K in Row_Index'Base (Dir.Entries_First) .. Row_Index'Base (Dir.Entries_First + Dir.Entries_Count) - 1
            loop
               Ent := E (K);
               if Ent.Unknown16 /= 0 or else Ent.Unknown20 /= 0
                 or else Stage_Of (U64 (Ent.Version)) /= Stage_Byte (Release)
               then
                  Fail (C, T_Directory_Entry, U32 (K), "words" & Img (U64 (Ent.Unknown16)) & Img (U64 (Ent.Unknown20))
                        & ", version " & Hex (U64 (Ent.Version)));
               end if;
               M := Member_Of (S, Ns, Ent.Id);
               if M < 0 then
                  Fail (C, T_Directory_Entry, U32 (K), "no UCRF section of id" & Img (U64 (Ent.Id)));
               else
                  if Text (C, Ent.Name) /= Text (C, S (M).Name) then
                     Fail (C, T_Directory_Entry, U32 (K), "a name unlike that of UCRF section" & Img (U64 (Ent.Id)));
                  end if;
                  Tally (C, U64 (Ent.Kind));
                  if S (M).Body_Table = Code (T_File) then
                     Member_Matches (C, M, U32 (K), Ent);
                  end if;
               end if;
            end loop;
         end if;
      end loop;
   end Directory_Members;

   procedure Fprt_Rectangles (C : in out Context) is
      Ns, Nb, Nw : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      B          : constant Numbers.Row_Access := Numbers.Get (C, Nb);
      W          : constant Word_Rows.Row_Access := Word_Rows.Get (C, Nw);
      Block      : Number_Block_Row;
      First      : Row_Index'Base;

      function Signed (V : U32) return Integer is
        (if V mod 2 ** 16 >= 2 ** 15 then Integer (V mod 2 ** 16) - 2 ** 16 else Integer (V mod 2 ** 16));
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("FPRT") then
            if S (I).Body_Table /= Code (T_Number_Block) or else B (Row_Index (S (I).Head)).Rest.Len /= 0
              or else B (Row_Index (S (I).Head)).Words_Count /= 6
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := B (Row_Index (S (I).Head));
               First := Row_Index'Base (Block.Words_First);
               if W (First + 1).Value /= 0 or else Signed (W (First + 2).Value) > Signed (W (First + 4).Value)
                 or else Signed (W (First + 3).Value) > Signed (W (First + 5).Value)
               then
                  Fail (C, T_Section, U32 (I), "values" & Img (U64 (W (First).Value)) & Img (U64 (W (First + 1).Value))
                        & Img (U64 (W (First + 2).Value)) & Img (U64 (W (First + 3).Value))
                        & Img (U64 (W (First + 4).Value)) & Img (U64 (W (First + 5).Value)));
               end if;
               Tally (C, U64 (W (First).Value));
            end if;
         end if;
      end loop;
   end Fprt_Rectangles;

   procedure Lpth_Paths (C : in out Context) is
      Ns, Nt, Nw : U32;
      S          : constant Sections.Row_Access := Sections.Get (C, Ns);
      T          : constant Blocks.Row_Access := Blocks.Get (C, Nt);
      W          : constant Word_Rows.Row_Access := Word_Rows.Get (C, Nw);
      Block      : Text_Block_Row;
      K          : Row_Index'Base;
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("LPTH") then
            if S (I).Body_Table /= Code (T_Text_Block)
              or else T (Row_Index (S (I).Head)).Form /= U32 (Text_Form'Pos (Text_Paths))
            then
               Fail (C, T_Section, U32 (I), "held in table" & Img (U64 (S (I).Body_Table)));
            else
               Block := T (Row_Index (S (I).Head));
               if Block.Rest.Len /= 0 then
                  Fail (C, T_Text_Block, S (I).Head, Img (U64 (Block.Rest.Len)) & " bytes after"
                        & Img (U64 (Block.Words_Count / 2)) & " paths");
               end if;
               K := Row_Index'Base (Block.Words_First);
               while K < Row_Index'Base (Block.Words_First) + Row_Index'Base (Block.Words_Count) loop
                  Tally (C, U64 (W (K).Value));
                  K := K + 2;
               end loop;
            end if;
         end if;
      end loop;
   end Lpth_Paths;

   procedure Libn_Clean (C : in out Context) is
      Ns, Nb, Nt : U32;
      Sections   : constant Byte_View_Access := Raw_Rows (C.Document, T_Section, Ns);
      Blocks     : constant Byte_View_Access := Raw_Rows (C.Document, T_Text_Block, Nb);
      Texts      : constant Byte_View_Access := Raw_Rows (C.Document, T_Text, Nt);
      Block      : U64;
      First, Cnt : U64;
      Content    : Span;
   begin
      for R in 1 .. U64 (Ns) loop
         if U32 (Field_Value (Sections, (R - 1) * Section_Size, Word)) = Tag_Libn
           and then Field_Value (Sections, (R - 1) * Section_Size + Body_Table_At, 2) = U64 (Code (T_Text_Block))
         then
            Block := Field_Value (Sections, (R - 1) * Section_Size + Body_At, Word) * U64 (Lw.Store.Row_Size (T_Text_Block));
            First := Field_Value (Blocks, Block + Offset (T_Text_Block, Texts_Slot), Word);
            Cnt := Field_Value (Blocks, Block + Offset (T_Text_Block, Texts_Slot) + Word, Word);
            for K in First .. First + Cnt - 1 loop
               exit when Cnt = 0;
               Content := (First => U32 (Field_Value (Texts, K * Span_Size, Word)),
                           Len => U32 (Field_Value (Texts, K * Span_Size + Word, Word)));
               declare
                  Bytes : constant String := Text (C, Content);
               begin
                  for J in Bytes'Range loop
                     if Character'Pos (Bytes (J)) < First_Printable or else Character'Pos (Bytes (J)) = Delete then
                        Fail (C, T_Text, U32 (K), "byte " & Hex (U64 (Character'Pos (Bytes (J)))) & " at"
                              & Img (U64 (J - Bytes'First)) & " of a library name");
                        exit;
                     end if;
                  end loop;
               end;
            end loop;
         end if;
      end loop;
   end Libn_Clean;

   procedure Link_Lists_Walked (C : in out Context) is
      N    : U32;
      Rows : constant Byte_View_Access := Raw_Rows (C.Document, T_Link_List, N);
      Rest : U64;
   begin
      for K in 1 .. U64 (N) loop
         Rest := Field_Value (Rows, (K - 1) * U64 (Lw.Store.Row_Size (T_Link_List)) + Offset (T_Link_List, Rest_Slot) + Word,
                              Word);
         if Rest /= 0 then
            Fail (C, T_Link_List, U32 (K - 1), "the walk stops" & Img (Rest) & " bytes short");
         end if;
      end loop;
   end Link_Lists_Walked;

   package Tag_Stores is new Rows_Of (Tag_Store_Row, T_Tag_Store);
   package Tag_Entries is new Rows_Of (Tag_Entry_Row, T_Tag_Entry);
   package Variant_Rows is new Rows_Of (Variant_Row, T_Variant);
   package Pool_Rows is new Rows_Of (Type_Pool_Row, T_Type_Pool);

   type Variant_Version is (Other_Major, Saving_Major);

   procedure Str_Sections_Framed (C : in out Context) is
      Ns : U32;
      S  : constant Sections.Row_Access := Sections.Get (C, Ns);
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("STR ") then
            Tally (C, U64 (S (I).Body_Table));
         end if;
      end loop;
   end Str_Sections_Framed;

   procedure Str_Pascal_Strings (C : in out Context) is
      Ns, Nt : U32;
      S      : constant Sections.Row_Access := Sections.Get (C, Ns);
      T      : constant Blocks.Row_Access := Blocks.Get (C, Nt);
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Tag = Fourcc ("STR ") and then S (I).Body_Table = Code (T_Text_Block) then
            if T (Row_Index (S (I).Head)).Form /= U32 (Text_Form'Pos (Text_Pascal)) then
               Fail (C, T_Section, U32 (I), "text block of form" & Img (U64 (T (Row_Index (S (I).Head)).Form)));
            end if;
            Tally (C, U64 (U32'Mod (S (I).Id)));
         end if;
      end loop;
   end Str_Pascal_Strings;

   procedure Tag_Values_Framed (C : in out Context) is
      Ns, Ne : U32;
      S      : constant Tag_Stores.Row_Access := Tag_Stores.Get (C, Ns);
      E      : constant Tag_Entries.Row_Access := Tag_Entries.Get (C, Ne);
   begin
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Form = U32 (Tag_Store_Form'Pos (Vi_Tags)) then
            for K in Row_Index'Base (S (I).Entries_First) .. Row_Index'Base (S (I).Entries_First)
              + Row_Index'Base (S (I).Entries_Count) - 1
            loop
               if E (K).Variant_Count > 1 then
                  Fail (C, T_Tag_Entry, U32 (K), Img (U64 (E (K).Variant_Count)) & " variants");
               end if;
               if E (K).Variant_Count = 0 then
                  Tally (C, U64 (S (I).Framing));
               end if;
            end loop;
         end if;
      end loop;
   end Tag_Values_Framed;

   procedure Variant_Versions (C : in out Context) is
      Ns, Nv : U32;
      S      : constant Save_Records.Row_Access := Save_Records.Get (C, Ns);
      V      : constant Variant_Rows.Row_Access := Variant_Rows.Get (C, Nv);
      Known  : constant Boolean := Ns /= 0;
      Major  : constant U32 := (if Known then S (0).Version / Major_Shift else 0);
   begin
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         Tally (C, U64 (Variant_Version'Pos (if Known and then V (I).Version / Major_Shift = Major then Saving_Major
                                             else Other_Major)));
      end loop;
   end Variant_Versions;

   package Type_Rows is new Rows_Of (Type_Row, T_Type);

   type Variant_String is (Text_String, Classed_String, Framed_String);

   String_Code         : constant := 16#30#;
   String_Length_Bytes : constant := 4;
   Tab                 : constant := 16#09#;
   Line_Feed           : constant := 16#0a#;
   Carriage_Return     : constant := 16#0d#;
   Printable_First     : constant := 16#20#;
   Byte_Shift          : constant := 2 ** 8;

   function Is_Text (P : Byte_View_Access; Len : U64; From : U64; To : U64) return Boolean is
     (To <= Len
      and then (for all K in From .. To - 1 => P (K) >= Printable_First or else P (K) in Tab | Line_Feed | Carriage_Return));

   function Be32 (P : Byte_View_Access; At_Byte : U64) return U32 is
     (((U32 (P (At_Byte)) * Byte_Shift + U32 (P (At_Byte + 1))) * Byte_Shift + U32 (P (At_Byte + 2))) * Byte_Shift
      + U32 (P (At_Byte + 3)));

   package Icon_Edit_Rows is new Rows_Of (Icon_Edit_Row, T_Icon_Edit);
   package Icon_Layer_Rows is new Rows_Of (Icon_Layer_Row, T_Icon_Layer);

   type Icon_Value is (Framed_Value, Classed_Value);

   Icon_Tag      : constant String := "NI_IconEditor";
   Other_Picture : constant := 0;
   Pixmap_Picture : constant := 1;
   Bits_Per_Byte : constant := 8;

   procedure Icon_Edits_Framed (C : in out Context) is
      Ns, Ne, Nv : U32;
      Ni     : constant U32 := Count_Of (C.Document, T_Icon_Edit);
      S      : constant Tag_Stores.Row_Access := Tag_Stores.Get (C, Ns);
      E      : constant Tag_Entries.Row_Access := Tag_Entries.Get (C, Ne);
      V      : constant Variant_Rows.Row_Access := Variant_Rows.Get (C, Nv);
      Framed : U64 := 0;
      Row    : Variant_Row;
      Icon   : Boolean;
   begin
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         if V (I).Edits_Count > 1 then
            Fail (C, T_Variant, U32 (I), Img (U64 (V (I).Edits_Count)) & " icon edits");
         end if;
         if V (I).Edits_Count /= 0 and then V (I).Classed.Len /= 0 then
            Fail (C, T_Variant, U32 (I), "an icon edit and classed bytes");
         end if;
      end loop;
      for I in 0 .. Row_Index'Base (Ns) - 1 loop
         if S (I).Form = U32 (Tag_Store_Form'Pos (Vi_Tags)) then
            for K in Row_Index'Base (S (I).Entries_First) .. Row_Index'Base (S (I).Entries_First)
              + Row_Index'Base (S (I).Entries_Count) - 1
            loop
               Icon := Text (C, E (K).Name) = Icon_Tag;
               if E (K).Variant_Count = 0 then
                  if Icon then
                     Fail (C, T_Tag_Entry, U32 (K), "an icon editor value that is not a variant");
                  end if;
               else
                  Row := V (Row_Index (E (K).Variant_First));
                  if not Icon then
                     if Row.Edits_Count /= 0 then
                        Fail (C, T_Tag_Entry, U32 (K), "an icon edit under another tag");
                     end if;
                  elsif Row.Edits_Count = 1 then
                     Framed := Framed + 1;
                     Tally (C, U64 (Icon_Value'Pos (Framed_Value)));
                  elsif Row.Classed.Len /= 0 then
                     Tally (C, U64 (Icon_Value'Pos (Classed_Value)));
                  else
                     Fail (C, T_Tag_Entry, U32 (K), "an icon editor value neither framed nor classed");
                  end if;
               end if;
            end loop;
         end if;
      end loop;
      if Framed /= U64 (Ni) then
         Fail (C, T_Icon_Edit, None, Img (U64 (Ni)) & " rows for" & Img (Framed) & " framed values");
      end if;
   end Icon_Edits_Framed;

   procedure Icon_Layer_Forms (C : in out Context) is
      Nl      : U32;
      L       : constant Icon_Layer_Rows.Row_Access := Icon_Layer_Rows.Get (C, Nl);
      Rows_In : Long_Long_Integer;
      Columns : Long_Long_Integer;
   begin
      for I in 0 .. Row_Index'Base (Nl) - 1 loop
         Tally (C, U64 (L (I).Form));
         if L (I).Form /= Other_Picture then
            Rows_In := Long_Long_Integer (L (I).Bottom) - Long_Long_Integer (L (I).Top);
            Columns := Long_Long_Integer (L (I).Right) - Long_Long_Integer (L (I).Left);
            if Rows_In < 0 or else Columns < 0
              or else Long_Long_Integer (L (I).Pixels.Len) * Bits_Per_Byte
                < Rows_In * Columns * Long_Long_Integer (L (I).Depth)
            then
               Fail (C, T_Icon_Layer, U32 (I), Img (U64 (L (I).Pixels.Len)) & " pixel bytes for" & Img (U64 (Rows_In))
                     & " by" & Img (U64 (Columns)) & " at depth" & Img (U64 (L (I).Depth)));
            end if;
            if L (I).Form = Pixmap_Picture and then L (I).Mask.Len /= 0 then
               Fail (C, T_Icon_Layer, U32 (I), "a mask without opcode 0x28");
            end if;
         end if;
      end loop;
   end Icon_Layer_Forms;

   procedure Icon_Edit_Layer_Counts (C : in out Context) is
      Ni    : U32;
      Edits : constant Icon_Edit_Rows.Row_Access := Icon_Edit_Rows.Get (C, Ni);
   begin
      for I in 0 .. Row_Index'Base (Ni) - 1 loop
         Tally (C, U64 (Edits (I).Layers_Count));
      end loop;
   end Icon_Edit_Layer_Counts;

   procedure Variant_Strings_Classed (C : in out Context) is
      Nv, Np, Nt, Nw : U32;
      V      : constant Variant_Rows.Row_Access := Variant_Rows.Get (C, Nv);
      P      : constant Pool_Rows.Row_Access := Pool_Rows.Get (C, Np);
      T      : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      W      : constant Word_Rows.Row_Access := Word_Rows.Get (C, Nw);
      Len    : U64;
      Bytes  : constant Byte_View_Access := Pool_View (C, Len);
      Pool   : Type_Pool_Row;
      Str    : Boolean;
      Data   : Span;
      Rest   : Span;
   begin
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         Str := False;
         Data := V (I).Data;
         Rest := V (I).Classed;
         if V (I).Pool_Count = 1 then
            Pool := P (Row_Index (V (I).Pool_First));
            Str := Pool.Top_Count = 1
              and then T (Row_Index (Pool.Types_First + W (Row_Index (Pool.Top_First)).Value)).Code = String_Code;
         end if;
         if V (I).Edits_Count /= 0 then
            if not Str or else Data.Len /= String_Length_Bytes then
               Fail (C, T_Variant, U32 (I), "an icon edit of a value that is not a string's length word");
            else
               Tally (C, U64 (Variant_String'Pos (Framed_String)));
            end if;
         elsif Rest.Len = 0 then
            if Str and then Data.Len >= String_Length_Bytes
              and then not Is_Text (Bytes, Len, U64 (Data.First) + String_Length_Bytes, U64 (Data.First) + U64 (Data.Len))
            then
               Fail (C, T_Variant, U32 (I), "a string that is not text is not classed");
            end if;
            if Str then
               Tally (C, U64 (Variant_String'Pos (Text_String)));
            end if;
         elsif not Str then
            Fail (C, T_Variant, U32 (I), "classed bytes of a value that is not a string");
         elsif Data.Len /= String_Length_Bytes or else Be32 (Bytes, U64 (Data.First)) /= Rest.Len
           or else Rest.First /= Data.First + String_Length_Bytes
           or else Is_Text (Bytes, Len, U64 (Rest.First), U64 (Rest.First) + U64 (Rest.Len))
         then
            Fail (C, T_Variant, U32 (I), "classed bytes that are not a string's after its length word, or are text");
         else
            Tally (C, U64 (Variant_String'Pos (Classed_String)));
         end if;
      end loop;
   end Variant_Strings_Classed;

   procedure Variant_Type_Counts (C : in out Context) is
      Nv, Np : U32;
      V      : constant Variant_Rows.Row_Access := Variant_Rows.Get (C, Nv);
      P      : constant Pool_Rows.Row_Access := Pool_Rows.Get (C, Np);
      Pool   : Type_Pool_Row;
   begin
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         if V (I).Pool_Count /= 1 then
            Fail (C, T_Variant, U32 (I), Img (U64 (V (I).Pool_Count)) & " pools");
         else
            Pool := P (Row_Index (V (I).Pool_First));
            if Pool.Grammar /= Lw.Types.Code (Lw.Types.Variant_Grammar) or else Pool.Top_Count > 1 then
               Fail (C, T_Variant, U32 (I), "grammar" & Img (U64 (Pool.Grammar)) & ","
                     & Img (U64 (Pool.Top_Count)) & " top-level types");
            end if;
            Tally (C, U64 (Pool.Types_Count));
         end if;
      end loop;
   end Variant_Type_Counts;

   procedure Variant_Attribute_Counts (C : in out Context) is
      Nv : U32;
      V  : constant Variant_Rows.Row_Access := Variant_Rows.Get (C, Nv);
   begin
      for I in 0 .. Row_Index'Base (Nv) - 1 loop
         for A in Row_Index'Base (V (I).Attributes_First) .. Row_Index'Base (V (I).Attributes_First)
           + Row_Index'Base (V (I).Attributes_Count) - 1
         loop
            if V (A).Attributes_Count /= 0 then
               Fail (C, T_Variant, U32 (I), "an attribute with" & Img (U64 (V (A).Attributes_Count)) & " attributes");
            end if;
         end loop;
         Tally (C, U64 (V (I).Attributes_Count));
      end loop;
   end Variant_Attribute_Counts;

end Declared_Laws;
