with Lw.Derived_Tags;
with Lw.Declared_Tags;
with Lw.Heap_Format;
with Lw.Encodings;    use Lw.Encodings;

package body Lw.Summaries is

   Saving_Version_Id : constant I32 := 4;
   Major_Unit        : constant := 2 ** 24;
   Minor_Unit        : constant := 2 ** 20;
   Patch_Unit        : constant := 2 ** 16;
   Byte_Unit         : constant := 256;
   Nibble_Unit       : constant := 16;
   Decimal_Base      : constant := 10;
   Mac_Os            : constant U16 := 4;
   Font_Count        : constant := 6;

   type Region_Code is (French, Japanese, Korean, Chinese);

   Region_Value : constant array (Region_Code) of U16 := [French => 1, Japanese => 14, Korean => 23, Chinese => 33];

   Region_Encoding : constant array (Region_Code) of Encoding :=
     [French => Windows_1252, Japanese => Shift_Jis, Korean => Euc_Kr, Chinese => Gbk];

   Font_Names : constant array (1 .. Font_Count) of String (1 .. 21) :=
     ["Microsoft YaHei UI   ", "SimSun               ", "Microsoft JhengHei UI", "Yu Gothic UI         ",
      Character'Val (16#83#) & Character'Val (16#81#) & Character'Val (16#83#) & Character'Val (16#43#)
      & Character'Val (16#83#) & Character'Val (16#8a#) & Character'Val (16#83#) & Character'Val (16#49#)
      & "             ",
      Character'Val (16#b8#) & Character'Val (16#bc#) & Character'Val (16#c0#) & Character'Val (16#ba#)
      & Character'Val (16#20#) & Character'Val (16#b0#) & Character'Val (16#ed#) & Character'Val (16#b5#)
      & Character'Val (16#f1#) & "            "];

   Font_Lengths : constant array (1 .. Font_Count) of Natural := [18, 6, 21, 12, 8, 9];

   Font_Encoding : constant array (1 .. Font_Count) of Encoding := [Gbk, Gbk, Big5, Shift_Jis, Shift_Jis, Euc_Kr];

   function Library_Bound (Sections : Section_Array; Blocks : Text_Block_Row_Array) return Length is
   begin
      for S of Sections loop
         if S.Tag = Lw.Declared_Tags.Libn then
            if S.Body_Table /= Code (T_Text_Block) or else Big (S.Head) >= Blocks'Length then
               return 0;
            end if;
            return Big'Min (Big (Blocks (Big (S.Head) + Blocks'First).Texts_Count) + 1, Length'Last);
         end if;
      end loop;
      return 0;
   end Library_Bound;

   function Font_Matches (Pool : Byte_Array; S : Span; K : Positive) return Boolean is
     (Pool'First = 0 and then Big (S.Len) = Big (Font_Lengths (K))
      and then (for all J in 1 .. Font_Lengths (K) =>
                  Pool (Big (S.First) + Big (J - 1)) = Character'Pos (Font_Names (K) (J))))
   with Pre => Pool'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len)) and then K <= Font_Count;

   procedure Hinted
     (Sections    : Section_Array;
      Pool        : Byte_Array;
      Versions    : Version_Row_Array;
      Font_Tables : Font_Table_Row_Array;
      Fonts       : Font_Row_Array;
      E           : out Encoding;
      B           : out Basis;
      Found       : out Boolean)
   with
     Pre => Sections'First = 0 and then Pool'First = 0
   is
      S : Section_Row;
   begin
      E := Windows_1252;
      B := Plain_Ascii;
      Found := True;
      for V of Versions loop
         if Big (V.Section) < Sections'Length then
            S := Sections (Big (V.Section) + Sections'First);
            if S.Tag = Lw.Declared_Tags.Vers and then S.Id = Saving_Version_Id then
               for R in Region_Code loop
                  if V.Region = Region_Value (R) then
                     E := Region_Encoding (R);
                     B := Region;
                     return;
                  end if;
               end loop;
            end if;
         end if;
      end loop;
      for T of Font_Tables loop
         if T.Platform = Mac_Os then
            E := Utf_8;
            B := Platform;
            return;
         end if;
      end loop;
      for F of Fonts loop
         if Fits (Pool'Length, Big (F.Name.First), Big (F.Name.Len)) then
            for K in 1 .. Font_Count loop
               if Font_Matches (Pool, F.Name, K) then
                  E := Font_Encoding (K);
                  B := Font;
                  return;
               end if;
            end loop;
         end if;
      end loop;
      Found := False;
   end Hinted;

   procedure Vote
     (Sections   : Section_Array;
      Pool       : Byte_Array;
      Texts      : Text_Array;
      Types      : Type_Array;
      Versions   : Version_Row_Array;
      Fonts      : Font_Row_Array;
      Blocks     : Text_Block_Row_Array;
      Link_Lists : Link_List_Row_Array;
      Objects    : Object_Row_Array;
      E          : out Encoding;
      B          : out Basis)
   with
     Pre => Pool'First = 0
   is
      V : Votes := No_Votes;
   begin
      for S of Sections loop
         Add (V, Pool, S.Name);
      end loop;
      for T of Texts loop
         Add (V, Pool, T.Content);
      end loop;
      for T of Types loop
         Add (V, Pool, T.Label);
      end loop;
      for T of Blocks loop
         Add (V, Pool, T.Text);
      end loop;
      for L of Link_Lists loop
         Add (V, Pool, L.Library);
      end loop;
      for F of Fonts loop
         Add (V, Pool, F.Name);
      end loop;
      for T of Versions loop
         Add (V, Pool, T.Version_Text);
         Add (V, Pool, T.Info_Text);
      end loop;
      for O of Objects loop
         Add (V, Pool, O.Label);
      end loop;
      Verdict (V, E, B);
   end Vote;

   function Heap_Objects (Records : Record_Array; H : Heap_Row) return Length with
     Pre => Records'First = 0,
     Post => Heap_Objects'Result <= Records'Length
   is
      N : Length := 0;
   begin
      if Big (H.Records_First) + Big (H.Records_Count) > Records'Length then
         return 0;
      end if;
      for I in Big (H.Records_First) .. Big (H.Records_First) + Big (H.Records_Count) - 1 loop
         pragma Loop_Invariant (N <= I - Big (H.Records_First) and then I < Records'Length);
         if Records (I).Shape = Lw.Heap_Format.Code (Lw.Heap_Format.Object) then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Heap_Objects;

   function Bounded_Count (Objects : Object_Row_Array; First : Big; Stop : Big) return Length with
     Pre => Objects'First = 0 and then 0 <= First and then First <= Stop and then Stop <= Objects'Length
   is
      N : Length := 0;
   begin
      for R in First .. Stop - 1 loop
         pragma Loop_Invariant (N <= R - First);
         if Objects (R).Has_Bounds /= 0 then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Bounded_Count;

   function Main_Root
     (Sections : Section_Array; Heaps : Heap_Array; Records : Record_Array; Objects : Object_Row_Array; Panel : Boolean)
      return U32
   with
     Pre => Records'First = 0 and then Objects'First = 0 and then Heaps'First = 0
   is
      Best       : U32 := None;
      Best_Count : Length := 0;
      First      : Length := 0;
      Stop       : Length;
      Count      : Length;
   begin
      for Kind_Panel in Boolean loop
         pragma Loop_Invariant (First <= Objects'Length);
         for S of Sections loop
            pragma Loop_Invariant (First <= Objects'Length);
            if S.Tag = (if Kind_Panel then Lw.Derived_Tags.Fphb else Lw.Derived_Tags.Bdhb)
              and then S.Body_Table = Code (T_Heap) and then Big (S.Head) < Heaps'Length
            then
               Stop := Big'Min (First + Heap_Objects (Records, Heaps (Big (S.Head))), Objects'Length);
               if Kind_Panel = Panel and then First /= Stop then
                  Count := Bounded_Count (Objects, First, Stop);
                  if Count > Best_Count then
                     Best := U32 (First);
                     Best_Count := Count;
                  end if;
               end if;
               First := Stop;
            end if;
         end loop;
      end loop;
      return Best;
   end Main_Root;

   function Text_Block_Of (Sections : Section_Array; Blocks : Text_Block_Row_Array; Tag : U32) return Big with
     Post => Text_Block_Of'Result = -1 or else Text_Block_Of'Result in Blocks'Range
   is
   begin
      for S of Sections loop
         if S.Tag = Tag then
            if S.Body_Table /= Code (T_Text_Block) or else Big (S.Head) >= Blocks'Length then
               return -1;
            end if;
            return Big (S.Head) + Blocks'First;
         end if;
      end loop;
      return -1;
   end Text_Block_Of;

   procedure Version_Of (Sections : Section_Array; Versions : Version_Row_Array; Summary : in out Summary_Row) is
      Word : U32;
      Bcd  : U32;
   begin
      for S of Sections loop
         if S.Name_Order = 0 then
            Summary.Name := S.Name;
         end if;
         if S.Tag = Lw.Declared_Tags.Vers and then S.Id = Saving_Version_Id and then S.Body_Table = Code (T_Version)
           and then Summary.Version = None
         then
            Summary.Version := S.Head;
         end if;
      end loop;
      if Summary.Version /= None and then Big (Summary.Version) < Versions'Length then
         Word := Versions (Big (Summary.Version) + Versions'First).Version;
         Bcd := (Word / Major_Unit) mod Byte_Unit;
         Summary.Major := U16 (Bcd / Nibble_Unit * Decimal_Base + Bcd mod Nibble_Unit);
         Summary.Minor := U8 ((Word / Minor_Unit) mod Nibble_Unit);
         Summary.Patch := U8 ((Word / Patch_Unit) mod Nibble_Unit);
      end if;
   end Version_Of;

   procedure Build
     (Sections    : Section_Array;
      Heaps       : Heap_Array;
      Records     : Record_Array;
      Pool        : Byte_Array;
      Texts       : Text_Array;
      Types       : Type_Array;
      Versions    : Version_Row_Array;
      Font_Tables : Font_Table_Row_Array;
      Fonts       : Font_Row_Array;
      Blocks      : Text_Block_Row_Array;
      Link_Lists  : Link_List_Row_Array;
      Objects     : Object_Row_Array;
      Base        : Length;
      Summary     : out Summary_Row;
      Libraries   : in out Text_Array;
      Made        : out Length)
   is
      E     : Encoding;
      B     : Basis;
      Found : Boolean;
      T     : Big;
      Block : Text_Block_Row;
   begin
      Made := 0;
      Summary :=
        (Name => Empty, Title => Empty, Version => None, Major => 0, Minor => 0, Patch => 0,
         Libraries_First => U32 (Base), Libraries_Count => 0,
         Diagram => Main_Root (Sections, Heaps, Records, Objects, False),
         Panel => Main_Root (Sections, Heaps, Records, Objects, True), Text_Encoding => 0, Text_Encoding_Basis => 0);
      Hinted (Sections, Pool, Versions, Font_Tables, Fonts, E, B, Found);
      if not Found then
         Vote (Sections, Pool, Texts, Types, Versions, Fonts, Blocks, Link_Lists, Objects, E, B);
      end if;
      Summary.Text_Encoding := U32 (Encoding'Pos (E));
      Summary.Text_Encoding_Basis := U32 (Basis'Pos (B));
      Version_Of (Sections, Versions, Summary);
      T := Text_Block_Of (Sections, Blocks, Lw.Declared_Tags.Titl);
      if T >= 0 then
         Block := Blocks (T);
         if Block.Text.Len /= 0 then
            Summary.Title := Block.Text;
         elsif Block.Texts_Count /= 0 and then Big (Block.Texts_First) < Texts'Length then
            Summary.Title := Texts (Big (Block.Texts_First) + Texts'First).Content;
         end if;
      end if;
      T := Text_Block_Of (Sections, Blocks, Lw.Declared_Tags.Libn);
      if T >= 0 then
         Block := Blocks (T);
         if Block.Text.Len /= 0 and then Made < Libraries'Length then
            Libraries (Libraries'First + Made) := (Content => Block.Text);
            Made := Made + 1;
         end if;
         if Big (Block.Texts_First) + Big (Block.Texts_Count) <= Texts'Length then
            for K in Big (Block.Texts_First) .. Big (Block.Texts_First) + Big (Block.Texts_Count) - 1 loop
               pragma Loop_Invariant (Made <= Libraries'Length);
               exit when Made = Libraries'Length;
               Libraries (Libraries'First + Made) := Texts (K + Texts'First);
               Made := Made + 1;
            end loop;
         end if;
      end if;
      Summary.Libraries_Count := U32 (Made);
   end Build;

end Lw.Summaries;
