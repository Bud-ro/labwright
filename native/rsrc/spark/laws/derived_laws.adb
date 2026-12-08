with Lw;              use Lw;
with Lw.Rows;         use Lw.Rows;
with Lw.Types;        use Lw.Types;
with Lw.Table_Rows;   use Lw.Table_Rows;
with Lw.Heap_Format;
with Ada.Containers.Ordered_Sets;

package body Derived_Laws is

   package Sections is new Rows_Of (Section_Row, T_Section);
   package Records is new Rows_Of (Record_Row, T_Record);
   package Type_Rows is new Rows_Of (Type_Row, T_Type);
   package Links is new Rows_Of (Link_Row, T_Link);
   package Heap_Type_Rows is new Rows_Of (Heap_Types_Row, T_Heap_Types);
   package Objects is new Rows_Of (Object_Row, T_Object);
   package References is new Rows_Of (Reference_Row, T_Reference);
   package Classes is new Rows_Of (Class_Row, T_Class);
   package Attributes is new Rows_Of (Attribute_Row, T_Attribute);
   package Type_Codes is new Rows_Of (Type_Code_Row, T_Type_Code);
   package Link_Kinds is new Rows_Of (Link_Kind_Row, T_Link_Kind);
   package Refnum_Kinds is new Rows_Of (Named_Code_Row, T_Refnum_Kind);
   package Flavours is new Rows_Of (Named_Code_Row, T_Measure_Flavour);
   package Object_Texts is new Rows_Of (Object_Text_Row, T_Object_Text);
   package Labels is new Rows_Of (Label_Row, T_Label);
   package Views is new Rows_Of (Type_View_Row, T_Type_View);
   package Members is new Rows_Of (Type_Member_Row, T_Type_Member);
   package Words is new Rows_Of (Word_Row, T_Word);
   package Pools is new Rows_Of (Type_Pool_Row, T_Type_Pool);
   package Parts is new Rows_Of (Link_Part_Row, T_Link_Part);
   package Link_Names is new Rows_Of (Dependency_Name_Row, T_Link_Name);
   package Link_Paths is new Rows_Of (Link_Path_Row, T_Link_Path);
   package Stored_Texts is new Rows_Of (Text_Row, T_Text);
   package Derived_Texts is new Rows_Of (Text_Row, T_Derived_Text);
   package Summaries is new Rows_Of (Summary_Row, T_Summary);
   package Text_Runs is new Rows_Of (Text_Run_Row, T_Text_Run);
   package Images is new Rows_Of (Image_Row, T_Image);
   package Nodes is new Rows_Of (Node_Row, T_Node);
   package Draws is new Rows_Of (Draw_Row, T_Draw);

   use Lw.Heap_Format;

   function Last (N : U32) return Row_Index'Base is (Row_Index'Base (N) - 1);

   Heap_Kinds : constant := 2;
   Id_Spaces  : constant := 5;
   No_Row     : constant := 16#ffff#;

   type Space is (Ids_Attribute, Ids_Opcode, Ids_Reference, Ids_List, Ids_Token);

   type Row_Map is array (U16) of U32;

   Class_Row_Of     : array (0 .. Heap_Kinds - 1) of Row_Map := [others => [others => No_Row]];
   Attribute_Row_Of : array (Space) of Row_Map := [others => [others => No_Row]];
   Indexed          : Boolean := False;

   Last_Signal_Kind : U32 := None;
   Const_Value      : U32 := None;
   Type_Desc_Index  : U32 := None;
   Caption_Op       : U32 := None;
   Constant_Class   : U32 := None;
   Text_Label_Class : U32 := None;
   Xnode_Class      : U32 := None;
   Image_Res_Id     : U32 := None;

   Class_Shift      : constant := 2 ** 16;
   Max_Coordinate   : constant := 200_000;
   Rgb_Max          : constant := 16#ff_ffff#;
   Heap_Shift       : constant := 2 ** 8;
   Slot_Shift       : constant := 2;
   Space_Shift      : constant := 2 ** 16;
   Byte_Shift       : constant := 2 ** 8;
   High_Byte_Shift  : constant := 2 ** 24;
   U16_Limit        : constant := 16#ffff#;
   Signal_Reserved  : constant := 16#3000#;
   Flavour_Key      : constant := 2 ** 32;
   First_Printable  : constant U8 := 16#20#;
   Page_Mask_Id     : constant := 16#ff#;
   Value_Color      : constant := 3;
   Role_Unknown     : constant := 0;
   Role_Wire        : constant := 7;
   Family_Other     : constant := 0;
   Shape_Other      : constant := 13;
   Unnamed          : constant := 0;
   Heap_Diagram     : constant := 0;
   Heap_Panel       : constant := 1;
   Heap_Types_Compact : constant := 0;
   Node_Kind_Xnode  : constant := 8;
   Label_Hidden     : constant := 1;
   Part_Whole       : constant := 0;
   Unwhole_Flags  : constant := 16#70#;

   type Code_List is array (Positive range <>) of U8;

   Families_Not_Known : constant Code_List :=
     [16#54#, 16#60#, 16#62#, 16#63#, 16#64#, 16#65#, 16#73#, 16#74#, 16#80#, 16#83#, 16#f2#];

   Pins_Opaque_By_Tag : constant String :=
     "BDHP=1;CPTM=1;DFDS=1;DSTM=1;FPHP=1" &
     ";LIbd=1;LIds=1;LIvi=1;LST#=1;OMId=6" &
     ";PLM2=114;RSID=1;STR =25;UCRF=35;VIMV=9";

   Pins_Colour_Records_Rgb : constant String :=
     "0x2001=4969;0x202a=5;0x2045=2;0x2046=2;0x204e=2;0x2053=2;0x2054=4;0x207f=761;0x2080=583" &
     ";0x2101=13401;0x2102=2;0x2103=85;0x2105=8;0x2106=2;0x2107=2030;0x2145=2;0x2146=2;0x214e=2" &
     ";0x2153=2;0x2154=4;0x2180=446;0x2401=393703;0x2801=518424;0x2a01=1;0x2b01=121;0x6f01=477513" &
     ";0x11901=1";

   procedure Index_Catalogue is
      Nc, Na : U32;
      K      : constant Classes.Row_Access := Classes.Get ((others => <>), Nc);
      A      : constant Attributes.Row_Access := Attributes.Get ((others => <>), Na);
   begin
      if Indexed then
         return;
      end if;
      Indexed := True;
      for I in 0 .. Last (Nc) loop
         if K (I).Heap < Heap_Kinds then
            Class_Row_Of (Natural (K (I).Heap)) (K (I).Code) := U32 (I);
            if K (I).Heap = Heap_Diagram and then Catalogue_Text (K (I).Key) = "constant" then
               Constant_Class := U32 (K (I).Code);
            elsif K (I).Heap = Heap_Diagram and then Catalogue_Text (K (I).Key) = "text_label" then
               Text_Label_Class := U32 (K (I).Code);
            elsif K (I).Heap = Heap_Diagram and then Catalogue_Text (K (I).Key) = "xnode" then
               Xnode_Class := U32 (K (I).Code);
            end if;
         end if;
      end loop;
      for I in 0 .. Last (Na) loop
         if A (I).Space < Id_Spaces then
            Attribute_Row_Of (Space'Val (A (I).Space)) (A (I).Id) := U32 (I);
            if A (I).Space = Space'Pos (Ids_Attribute) then
               declare
                  Name : constant String := Catalogue_Text (A (I).Name);
               begin
                  if Name = "lastSignalKind" and then Last_Signal_Kind = None then
                     Last_Signal_Kind := U32 (A (I).Id);
                  elsif Name = "constValue" and then Const_Value = None then
                     Const_Value := U32 (A (I).Id);
                  elsif Name = "typeDescIndex" and then Type_Desc_Index = None then
                     Type_Desc_Index := U32 (A (I).Id);
                  elsif Name = "imageResID" and then Image_Res_Id = None then
                     Image_Res_Id := U32 (A (I).Id);
                  end if;
               end;
            elsif A (I).Space = Space'Pos (Ids_Opcode) and then Catalogue_Text (A (I).Name) = "caption"
              and then Caption_Op = None
            then
               Caption_Op := U32 (A (I).Id);
            end if;
         end if;
      end loop;
   end Index_Catalogue;

   function Space_Of (R : Record_Row) return Space is
     (if R.Shape = Code (Number) then Ids_Attribute
      elsif R.Shape = Code (Counted) then (if Has (R.Form, Opcode) then Ids_Opcode else Ids_Attribute)
      elsif R.Shape = Code (Reference) then Ids_Reference
      elsif R.Shape = Code (List) then Ids_List
      else Ids_Token);

   function Uncatalogued (R : Record_Row; Found : out Space) return Boolean is
   begin
      Found := Space_Of (R);
      if R.Shape = Code (Object) or else Attribute_Row_Of (Found) (R.Id) /= No_Row then
         return False;
      end if;
      return not (Found = Ids_List and then Attribute_Row_Of (Ids_Token) (R.Id) /= No_Row);
   end Uncatalogued;

   function Is_Attribute (R : Record_Row; Id : U32) return Boolean is
     (U32 (R.Id) = Id
      and then (R.Shape = Code (Number) or else (R.Shape = Code (Counted) and then not Has (R.Form, Opcode))));

   function Is_Opcode (R : Record_Row; Id : U32) return Boolean is
     (R.Shape = Code (Counted) and then Has (R.Form, Opcode) and then U32 (R.Id) mod (Page_Mask_Id + 1) = Id);

   function Class_Of (O : Object_Row) return U32 is
     (if O.Heap >= Heap_Kinds then No_Row else Class_Row_Of (Natural (O.Heap)) (O.Class_Code));

   type Own_Records is record
      At_Row : U32;
      Stop   : U32;
   end record;

   function Own (R : Records.Row_Access; N : U32; O : Object_Row) return Own_Records is
     (if O.Record_Of >= N then (0, 0) else (O.Record_Of + 1, R (Row_Index (O.Record_Of)).Scope_End));

   function Next (R : Records.Row_Access; It : in out Own_Records; K : out U32) return Boolean is
   begin
      if It.At_Row >= It.Stop then
         K := None;
         return False;
      end if;
      K := It.At_Row;
      It.At_Row := (if R (Row_Index (K)).Shape = Code (Object) then R (Row_Index (K)).Scope_End else K + 1);
      return True;
   end Next;

   procedure Type_Codes_Catalogued (C : in out Context) is
      Nt, Nc : U32;
      T      : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      K      : constant Type_Codes.Row_Access := Type_Codes.Get (C, Nc);
      Found  : Boolean;
   begin
      for I in 0 .. Last (Nt) loop
         Found := False;
         for J in 0 .. Last (Nc) loop
            if K (J).Code = T (I).Code then
               Found := True;
               if K (J).Shape /= T (I).Shape then
                  Fail (C, T_Type, U32 (I), "code " & Hex (U64 (T (I).Code)) & " has shape" & T (I).Shape'Image
                        & ", its catalogue row" & K (J).Shape'Image);
               end if;
               exit;
            end if;
         end loop;
         if not Found then
            Tally (C, U64 (T (I).Code));
         end if;
      end loop;
   end Type_Codes_Catalogued;

   function Listed (Rows : Refnum_Kinds.Row_Access; N : U32; Code : U32) return Boolean is
     (for some I in 0 .. Last (N) => Rows (I).Code = Code);

   function Listed (Rows : Flavours.Row_Access; N : U32; Code : U32) return Boolean is
     (for some I in 0 .. Last (N) => Rows (I).Code = Code);

   procedure Refnum_Kinds_Catalogued (C : in out Context) is
      Nt, Nk, Nf : U32;
      T          : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      K          : constant Refnum_Kinds.Row_Access := Refnum_Kinds.Get (C, Nk);
      F          : constant Flavours.Row_Access := Flavours.Get (C, Nf);
   begin
      for I in 0 .. Last (Nt) loop
         if T (I).Shape = Code (Refnum) and then not Listed (K, Nk, T (I).A) then
            Tally (C, U64 (T (I).A));
         end if;
         if T (I).Shape = Code (Measure) and then not Listed (F, Nf, T (I).A) then
            Tally (C, Flavour_Key + U64 (T (I).A));
         end if;
      end loop;
   end Refnum_Kinds_Catalogued;

   procedure Type_Code_Families (C : in out Context) is
      N : U32;
      K : constant Type_Codes.Row_Access := Type_Codes.Get (C, N);
   begin
      for I in 0 .. Last (N) loop
         declare
            Is_Listed : constant Boolean := (for some E of Families_Not_Known => E = K (I).Code);
         begin
            if K (I).Family = Family_Other and then K (I).Shape /= Shape_Other and then not Is_Listed then
               Fail (C, T_Type_Code, U32 (I), "code " & Hex (U64 (K (I).Code)) & " of shape" & K (I).Shape'Image
                     & " is of no family and is not listed");
            end if;
            if Is_Listed and then K (I).Family /= Family_Other then
               Fail (C, T_Type_Code, U32 (I), "code " & Hex (U64 (K (I).Code)) & " is listed as of no known family and has family"
                     & K (I).Family'Image);
            end if;
            if K (I).Family = Family_Other then
               Tally (C, U64 (K (I).Code));
            end if;
         end;
      end loop;
   end Type_Code_Families;

   procedure Link_Kinds_Catalogued (C : in out Context) is
      Nl, Nk : U32;
      L      : constant Links.Row_Access := Links.Get (C, Nl);
      K      : constant Link_Kinds.Row_Access := Link_Kinds.Get (C, Nk);
   begin
      for I in 0 .. Last (Nl) loop
         if not (for some J in 0 .. Last (Nk) => K (J).Kind = L (I).Kind) then
            Tally (C, U64 (L (I).Kind));
         end if;
      end loop;
   end Link_Kinds_Catalogued;

   procedure Opaque_By_Tag (C : in out Context) is
      N : U32;
      S : constant Sections.Row_Access := Sections.Get (C, N);
   begin
      for I in 0 .. Last (N) loop
         if S (I).Body_Table = Code (T_Opaque) then
            Tally (C, U64 (S (I).Tag));
         end if;
      end loop;
   end Opaque_By_Tag;

   procedure Uncatalogued_Records (C : in out Context) is
      N     : U32;
      R     : constant Records.Row_Access := Records.Get (C, N);
      Found : Space;
   begin
      Index_Catalogue;
      for I in 0 .. Last (N) loop
         if Uncatalogued (R (I), Found) then
            Tally (C, U64 (Space'Pos (Found)));
         end if;
      end loop;
   end Uncatalogued_Records;

   package Key_Sets is new Ada.Containers.Ordered_Sets (U64);

   Uncatalogued_Ids : Key_Sets.Set;

   procedure Uncatalogued_Record_Ids (C : in out Context) is
      N     : U32;
      R     : constant Records.Row_Access := Records.Get (C, N);
      Found : Space;
   begin
      Index_Catalogue;
      for I in 0 .. Last (N) loop
         if Uncatalogued (R (I), Found) then
            Uncatalogued_Ids.Include (U64 (Space'Pos (Found)) * Space_Shift + U64 (R (I).Id));
         end if;
      end loop;
   end Uncatalogued_Record_Ids;

   procedure Uncatalogued_Record_Ids_Finish (C : in out Context) is
      Counts : array (Space) of U64 := [others => 0];
   begin
      for K of Uncatalogued_Ids loop
         Counts (Space'Val (K / Space_Shift)) := Counts (Space'Val (K / Space_Shift)) + 1;
      end loop;
      Uncatalogued_Ids.Clear;
      for S in Space loop
         if Counts (S) /= 0 then
            Tally (C, U64 (Space'Pos (S)), Counts (S));
         end if;
      end loop;
   end Uncatalogued_Record_Ids_Finish;

   procedure Colour_Records_Rgb (C : in out Context) is
      N    : U32;
      R    : constant Records.Row_Access := Records.Get (C, N);
      Na   : U32;
      A    : constant Attributes.Row_Access := Attributes.Get (C, Na);
      Row  : U32;
   begin
      Index_Catalogue;
      for I in 0 .. Last (N) loop
         if R (I).Shape = Code (Number) then
            Row := Attribute_Row_Of (Ids_Attribute) (R (I).Id);
            if Row /= No_Row and then A (Row_Index (Row)).Value = Value_Color and then R (I).Value > Rgb_Max then
               Tally (C, U64 (R (I).Id) * Byte_Shift + U64 (R (I).Value / High_Byte_Shift));
            end if;
         end if;
      end loop;
   end Colour_Records_Rgb;

   procedure Classes_Catalogued (C : in out Context) is
      N : U32;
      O : constant Objects.Row_Access := Objects.Get (C, N);
   begin
      Index_Catalogue;
      for I in 0 .. Last (N) loop
         if Class_Of (O (I)) = No_Row then
            Tally (C, U64 (O (I).Heap) * Class_Shift + U64 (O (I).Class_Code));
         end if;
      end loop;
   end Classes_Catalogued;

   procedure Classes_Occur (C : in out Context) is
      N : U32;
      O : constant Objects.Row_Access := Objects.Get (C, N);
   begin
      for I in 0 .. Last (N) loop
         Tally (C, U64 (O (I).Heap) * Class_Shift + U64 (O (I).Class_Code));
      end loop;
   end Classes_Occur;

   procedure Classes_Occur_Finish (C : in out Context) is
      N : U32;
      K : constant Classes.Row_Access := Classes.Get (C, N);
   begin
      if not Pinned_Run then
         return;
      end if;
      for I in 0 .. Last (N) loop
         if K (I).Standing /= Unnamed
           and then not States (C.Law).Tallies.Contains (U64 (K (I).Heap) * Class_Shift + U64 (K (I).Code))
         then
            Fail (C, T_Class, U32 (I), (if K (I).Heap = Heap_Diagram then "diagram" else "panel") & " class "
                  & Hex (U64 (K (I).Code)) & " """ & Catalogue_Text (K (I).Name) & """ occurs in no document");
         end if;
      end loop;
      States (C.Law).Tallies.Clear;
   end Classes_Occur_Finish;

   procedure Roles_Follow_Catalogue (C : in out Context) is
      N   : U32;
      O   : constant Objects.Row_Access := Objects.Get (C, N);
      Nk  : U32;
      K   : constant Classes.Row_Access := Classes.Get (C, Nk);
      Row : U32;
   begin
      Index_Catalogue;
      for I in 0 .. Last (N) loop
         Row := Class_Of (O (I));
         if Row /= No_Row and then Row < Nk and then K (Row_Index (Row)).Role /= Role_Unknown
           and then U16 (O (I).Role) /= K (Row_Index (Row)).Role
         then
            Fail (C, T_Object, U32 (I), "a " & Catalogue_Text (K (Row_Index (Row)).Key) & " with role" & O (I).Role'Image
                  & ", its class's" & K (Row_Index (Row)).Role'Image);
         end if;
      end loop;
   end Roles_Follow_Catalogue;

   function Caption_Text (C : Context; At_Offset : U32; Len : U32) return Boolean is
      T : constant String := Text (C, (First => At_Offset, Len => Len));
   begin
      return T'Length > 0
        and then (for all Ch of T =>
                    Character'Pos (Ch) >= First_Printable or else Ch in ASCII.HT | ASCII.LF | ASCII.CR);
   end Caption_Text;

   procedure Captions_Label (C : in out Context) is
      N  : U32;
      O  : constant Objects.Row_Access := Objects.Get (C, N);
      Nr : U32;
      R  : constant Records.Row_Access := Records.Get (C, Nr);
      It : Own_Records;
      K  : U32;
   begin
      Index_Catalogue;
      for I in 0 .. Last (N) loop
         It := Own (R, Nr, O (I));
         while Next (R, It, K) loop
            if Is_Opcode (R (Row_Index (K)), Caption_Op) then
               if Caption_Text (C, R (Row_Index (K)).Value, R (Row_Index (K)).Extent) and then O (I).Label.Len = 0 then
                  Fail (C, T_Object, U32 (I), "a caption of" & R (Row_Index (K)).Extent'Image & " bytes and no label");
               end if;
               exit;
            end if;
         end loop;
      end loop;
   end Captions_Label;

   procedure Object_Tree_Nests (C : in out Context) is
      N : U32;
      O : constant Objects.Row_Access := Objects.Get (C, N);
      K : U32;
   begin
      for I in 0 .. Last (N) loop
         if O (I).End_Of <= U32 (I) or else O (I).End_Of > N then
            Fail (C, T_Object, U32 (I), "end" & O (I).End_Of'Image);
         end if;
         if O (I).Parent = None then
            if O (I).Depth /= 0 then
               Fail (C, T_Object, U32 (I), "a root at depth" & O (I).Depth'Image);
            end if;
         else
            declare
               P : constant Object_Row := O (Row_Index (O (I).Parent));
            begin
               if O (I).Parent >= U32 (I) or else O (I).End_Of > P.End_Of then
                  Fail (C, T_Object, U32 (I), "outside its parent" & O (I).Parent'Image);
               end if;
               if O (I).Depth /= P.Depth + 1 then
                  Fail (C, T_Object, U32 (I), "depth" & O (I).Depth'Image & " under a parent at depth" & P.Depth'Image);
               end if;
               if O (I).Heap /= P.Heap then
                  Fail (C, T_Object, U32 (I), "in heap" & O (I).Heap'Image & " under a parent in heap" & P.Heap'Image);
               end if;
            end;
         end if;
      end loop;
      for I in 0 .. Last (N) loop
         K := U32 (I) + 1;
         while K < O (I).End_Of loop
            if O (Row_Index (K)).Parent /= U32 (I) then
               Fail (C, T_Object, K, "a child of" & I'Image & " whose parent is" & O (Row_Index (K)).Parent'Image);
            end if;
            K := O (Row_Index (K)).End_Of;
         end loop;
      end loop;
   end Object_Tree_Nests;

   package Oid_Sets is new Ada.Containers.Ordered_Sets (U32);

   procedure Object_Ids_Unique (C : in out Context) is
      N     : U32;
      O     : constant Objects.Row_Access := Objects.Get (C, N);
      Seen  : Oid_Sets.Set;
      Twice : Oid_Sets.Set;
   begin
      for I in 0 .. Last (N) loop
         if Seen.Contains (O (I).Oid) then
            if not Twice.Contains (O (I).Oid) then
               Twice.Insert (O (I).Oid);
               Fail (C, T_Object, None, "oid" & O (I).Oid'Image & " is held by more than one object");
            end if;
         else
            Seen.Insert (O (I).Oid);
         end if;
      end loop;
   end Object_Ids_Unique;

   procedure Object_Bounds_Sane (C : in out Context) is
      N : U32;
      O : constant Objects.Row_Access := Objects.Get (C, N);
      function Far (V : Lw.I32) return Boolean is (V < -Max_Coordinate or else V > Max_Coordinate);
   begin
      for I in 0 .. Last (N) loop
         if O (I).Has_Bounds /= 0
           and then (Far (O (I).Left) or else Far (O (I).Top) or else Far (O (I).Right) or else Far (O (I).Bottom))
         then
            Fail (C, T_Object, U32 (I), "bounds" & O (I).Left'Image & O (I).Top'Image & O (I).Right'Image
                  & O (I).Bottom'Image);
         end if;
      end loop;
   end Object_Bounds_Sane;

   type Four is array (0 .. 3) of U32;

   function Colours (O : Object_Row) return Four is [O.Background, O.Foreground, O.Content, O.Chrome];

   procedure Object_Colors_Rgb (C : in out Context) is
      N : U32;
      O : constant Objects.Row_Access := Objects.Get (C, N);
   begin
      for I in 0 .. Last (N) loop
         for K in Four'Range loop
            if Colours (O (I)) (K) /= None and then Colours (O (I)) (K) > Rgb_Max then
               Fail (C, T_Object, U32 (I), "colour" & K'Image & " is " & Hex (U64 (Colours (O (I)) (K))));
            end if;
         end loop;
      end loop;
   end Object_Colors_Rgb;

   procedure Object_Colours (C : in out Context) is
      N : U32;
      O : constant Objects.Row_Access := Objects.Get (C, N);
   begin
      for I in 0 .. Last (N) loop
         for K in Four'Range loop
            if Colours (O (I)) (K) /= None then
               Tally (C, U64 (O (I).Heap) * Heap_Shift + U64 (K) * Slot_Shift + (if O (I).Has_Bounds /= 0 then 1 else 0));
            end if;
         end loop;
      end loop;
   end Object_Colours;

   procedure Objects_By_Heap (C : in out Context) is
      N : U32;
      O : constant Objects.Row_Access := Objects.Get (C, N);
   begin
      for I in 0 .. Last (N) loop
         Tally (C, U64 (O (I).Heap));
      end loop;
   end Objects_By_Heap;

   procedure References_Resolve (C : in out Context) is
      N  : U32;
      O  : constant Objects.Row_Access := Objects.Get (C, N);
      Nr : U32;
      R  : constant References.Row_Access := References.Get (C, Nr);
   begin
      for I in 0 .. Last (Nr) loop
         if R (I).Target = None then
            Tally (C, U64 (R (I).Kind));
         elsif R (I).Target >= N or else O (Row_Index (R (I).Target)).Oid /= R (I).Target_Oid then
            Fail (C, T_Reference, U32 (I), "target" & R (I).Target'Image & " does not hold oid" & R (I).Target_Oid'Image);
         end if;
      end loop;
   end References_Resolve;

   procedure Signal_Kinds (C : in out Context; Reserved : Boolean) is
      N  : U32;
      O  : constant Objects.Row_Access := Objects.Get (C, N);
      Nr : U32;
      R  : constant Records.Row_Access := Records.Get (C, Nr);
      It : Own_Records;
      K  : U32;
   begin
      Index_Catalogue;
      for I in 0 .. Last (N) loop
         if O (I).Role = Role_Wire then
            It := Own (R, Nr, O (I));
            while Next (R, It, K) loop
               if Is_Attribute (R (Row_Index (K)), Last_Signal_Kind)
                 and then (if Reserved then (R (Row_Index (K)).Value and Signal_Reserved) /= 0
                           else R (Row_Index (K)).Value > U16_Limit)
               then
                  Fail (C, T_Record, K, "lastSignalKind " & Hex (U64 (R (Row_Index (K)).Value)) & " of object" & I'Image
                        & (if Reserved then " sets bit 12 or 13" else " is wider than 16 bits"));
               end if;
            end loop;
         end if;
      end loop;
   end Signal_Kinds;

   procedure Signal_Kinds_U16 (C : in out Context) is
   begin
      Signal_Kinds (C, False);
   end Signal_Kinds_U16;

   procedure Signal_Kind_Bits_Clear (C : in out Context) is
   begin
      Signal_Kinds (C, True);
   end Signal_Kind_Bits_Clear;

   procedure Const_Values_On_Constants (C : in out Context) is
      N    : U32;
      O    : constant Objects.Row_Access := Objects.Get (C, N);
      Nr   : U32;
      R    : constant Records.Row_Access := Records.Get (C, Nr);
      It   : Own_Records;
      K    : U32;
      Held : U32;
   begin
      Index_Catalogue;
      for I in 0 .. Last (N) loop
         if O (I).Heap = Heap_Diagram then
            Held := 0;
            It := Own (R, Nr, O (I));
            while Next (R, It, K) loop
               if Is_Attribute (R (Row_Index (K)), Const_Value) then
                  Held := Held + 1;
               end if;
            end loop;
            if Held /= 0 and then U32 (O (I).Class_Code) /= Constant_Class then
               Fail (C, T_Object, U32 (I), "a constValue record on class " & Hex (U64 (O (I).Class_Code)));
            end if;
            if Held > 1 then
               Fail (C, T_Object, U32 (I), Held'Image & " constValue records");
            end if;
         end if;
      end loop;
   end Const_Values_On_Constants;

   package C_Heaps is new Rows_Of (C_Heap_Row, T_C_Heap);

   C_Number_First   : constant := 16#04#;
   C_Number_Last    : constant := 16#06#;
   C_Close_First    : constant := 16#08#;
   C_Close_Last     : constant := 16#0b#;
   C_Open_First     : constant := 16#10#;
   C_Open_Last      : constant := 16#13#;
   C_Listed_Last    : constant := 16#17#;
   C_Plain_Last     : constant := 16#1f#;
   C_Page_Mask      : constant := 16#03#;
   C_Counted_High   : constant := 16#c#;
   C_Half_Marker    : constant := 16#ff#;
   C_Word_Marker    : constant := 16#fe#;
   C_Tag_Short      : constant := 16#fb#;
   C_Tag_Oid        : constant := 16#fd#;
   C_Tag_Number     : constant := 16#fe#;
   C_Tag_Number_Fa  : constant := 16#fa#;
   C_Tag_Empty      : constant := 16#f8#;
   C_Max_Depth      : constant := 1024;

   type Id_List is array (Positive range <>) of Natural;

   C_Eight_Byte_Ids : constant Id_List :=
     [16#1f#, 16#22#, 16#23#, 16#2d#, 16#4a#, 16#4c#, 16#5f#, 16#7a#, 16#87#, 16#8b#, 16#d6#, 16#10d#, 16#129#, 16#163#,
      16#164#];

   type C_Stream is record
      Framed : Boolean := False;
      Oids   : Natural := 0;
      Eights : Natural := 0;
   end record;

   function Read_C_Stream (S : String) return C_Stream is
      Out_S : C_Stream;
      Stack : array (1 .. C_Max_Depth) of Natural := [others => 0];
      Depth : Natural := 0;
      P     : Natural := S'First;
      L, Id, N, Q, Head, Len, Width, High, Low : Natural;

      function B (K : Natural) return Natural is (Character'Pos (S (K)));
   begin
      while P <= S'Last loop
         if S'Last - P < 1 then
            return Out_S;
         end if;
         L := B (P);
         Id := (L mod (C_Page_Mask + 1)) * 256 + B (P + 1);
         if L <= C_Plain_Last then
            if L in C_Close_First .. C_Close_Last then
               if Depth = 0 or else Stack (Depth) /= Id then
                  return Out_S;
               end if;
               Depth := Depth - 1;
               P := P + 2;
            elsif L in C_Number_First .. C_Number_Last then
               if (for some E of C_Eight_Byte_Ids => E = Id) then
                  Out_S.Eights := Out_S.Eights + 1;
               end if;
               P := P + 2;
            elsif L in C_Open_First .. C_Listed_Last and then S'Last - P >= 3
              and then B (P + 3) in C_Tag_Short | C_Tag_Oid | C_Tag_Number | C_Tag_Number_Fa | C_Tag_Empty
            then
               N := B (P + 2);
               Q := P + 3;
               for K in 1 .. N loop
                  if Q > S'Last then
                     return Out_S;
                  end if;
                  if B (Q) = C_Tag_Short then
                     Q := Q + 1 + 2 * N;
                     exit;
                  elsif B (Q) = C_Tag_Number or else B (Q) = C_Tag_Number_Fa then
                     Q := Q + 3;
                  elsif B (Q) = C_Tag_Oid then
                     Out_S.Oids := Out_S.Oids + 1;
                     Q := Q + 1;
                  elsif B (Q) = C_Tag_Empty then
                     Q := Q + 1;
                  else
                     return Out_S;
                  end if;
               end loop;
               if Q > S'Last + 1 then
                  return Out_S;
               end if;
               if L <= C_Open_Last then
                  if Depth = C_Max_Depth then
                     return Out_S;
                  end if;
                  Depth := Depth + 1;
                  Stack (Depth) := Id;
               end if;
               P := Q;
            else
               P := P + 2;
            end if;
         else
            Low := L mod 16;
            High := L / 16;
            if Low not in C_Number_First .. C_Number_Last then
               return Out_S;
            end if;
            if High = C_Counted_High then
               if S'Last - P < 2 then
                  return Out_S;
               end if;
               Head := 3;
               Len := B (P + 2);
               if Len = C_Half_Marker then
                  if S'Last - P < 4 then
                     return Out_S;
                  end if;
                  Len := B (P + 3) * 256 + B (P + 4);
                  Head := 5;
               elsif Len = C_Word_Marker then
                  if S'Last - P < 6 or else B (P + 3) /= 0 then
                     return Out_S;
                  end if;
                  Len := ((B (P + 4) * 256) + B (P + 5)) * 256 + B (P + 6);
                  Head := 7;
               end if;
               if S'Last - P + 1 < Head or else S'Last - P + 1 - Head < Len then
                  return Out_S;
               end if;
               P := P + Head + Len;
            else
               case High is
                  when 16#0# | 16#e# => Width := 0;
                  when 16#2# => Width := 1;
                  when 16#4# => Width := 2;
                  when 16#6# => Width := 3;
                  when 16#8# => Width := 4;
                  when others => return Out_S;
               end case;
               if S'Last - P + 1 < 2 + Width then
                  return Out_S;
               end if;
               P := P + 2 + Width;
            end if;
         end if;
      end loop;
      Out_S.Framed := Depth = 0;
      return Out_S;
   end Read_C_Stream;

   procedure C_Heap_Streams_Frame (C : in out Context) is
      N : U32;
      H : constant C_Heaps.Row_Access := C_Heaps.Get (C, N);
   begin
      for I in 0 .. Last (N) loop
         if not Read_C_Stream (Text (C, H (I).Stream)).Framed then
            Fail (C, T_C_Heap, U32 (I), "a stream of" & H (I).Stream.Len'Image & " bytes that does not read as records to its end");
         end if;
      end loop;
   end C_Heap_Streams_Frame;

   procedure C_Heap_Values_Counted (C : in out Context) is
      N : U32;
      H : constant C_Heaps.Row_Access := C_Heaps.Get (C, N);
      S : C_Stream;
   begin
      for I in 0 .. Last (N) loop
         S := Read_C_Stream (Text (C, H (I).Stream));
         if S.Framed and then U64 (S.Oids) + 4 * U64 (S.Eights) /= U64 (H (I).Values_Count) then
            Fail (C, T_C_Heap, U32 (I), H (I).Values_Count'Image & " values where its items tagged 0xfd and eight-byte ids call for"
                  & U64'Image (U64 (S.Oids) + 4 * U64 (S.Eights)));
         end if;
      end loop;
   end C_Heap_Values_Counted;

   Ring_Value_List  : constant := 16#1ea#;
   Std_Num_Min_List : constant := 16#220#;
   Std_Num_Inc_List : constant := 16#222#;
   F64_Bytes        : constant := 8;
   Enum_Ring_Class  : constant := 16#57#;

   procedure Eight_Byte_List_Entries (C : in out Context) is
      Nr : U32;
      R  : constant Records.Row_Access := Records.Get (C, Nr);
      J  : U32;
   begin
      for K in 0 .. Last (Nr) loop
         if R (K).Shape = Code (List)
           and then (R (K).Id = Ring_Value_List or else R (K).Id in Std_Num_Min_List .. Std_Num_Inc_List)
         then
            J := U32 (K) + 1;
            while J < R (K).Scope_End loop
               if R (Row_Index (J)).Shape = Code (Counted) and then R (Row_Index (J)).Extent /= F64_Bytes then
                  Fail (C, T_Record, J, "a bytes record of" & R (Row_Index (J)).Extent'Image & " bytes in list "
                        & Hex (U64 (R (K).Id)));
               end if;
               J := R (Row_Index (J)).Scope_End;
            end loop;
         end if;
      end loop;
   end Eight_Byte_List_Entries;

   procedure Ring_Value_Lists_In_Rings (C : in out Context) is
      N     : U32;
      O     : constant Objects.Row_Access := Objects.Get (C, N);
      Nr    : U32;
      R     : constant Records.Row_Access := Records.Get (C, Nr);
      It    : Own_Records;
      K     : U32;
      Lists : U32 := 0;
      Owned : U32 := 0;
   begin
      for I in 0 .. Last (Nr) loop
         if R (I).Shape = Code (List) and then R (I).Id = Ring_Value_List then
            Lists := Lists + 1;
         end if;
      end loop;
      for I in 0 .. Last (N) loop
         if O (I).Class_Code = Enum_Ring_Class then
            It := Own (R, Nr, O (I));
            while Next (R, It, K) loop
               if R (Row_Index (K)).Shape = Code (List) and then R (Row_Index (K)).Id = Ring_Value_List then
                  Owned := Owned + 1;
               end if;
            end loop;
         end if;
      end loop;
      if Owned /= Lists then
         Fail (C, T_Record, None, Owned'Image & " of" & Lists'Image & " lists 0x1ea lie in an enum or ring");
      end if;
   end Ring_Value_Lists_In_Rings;

   function Is_Bytes_Attribute (R : Record_Row; Id : U32) return Boolean is
     (R.Shape = Code (Counted) and then Is_Attribute (R, Id));

   function Owned_Bytes_Attributes (C : Context; Heap : U8; Class : U16; Id : U32) return U32 is
      N     : U32;
      O     : constant Objects.Row_Access := Objects.Get (C, N);
      Nr    : U32;
      R     : constant Records.Row_Access := Records.Get (C, Nr);
      It    : Own_Records;
      K     : U32;
      Owned : U32 := 0;
   begin
      for I in 0 .. Last (N) loop
         if O (I).Heap = Heap and then O (I).Class_Code = Class then
            It := Own (R, Nr, O (I));
            while Next (R, It, K) loop
               if Is_Bytes_Attribute (R (Row_Index (K)), Id) then
                  Owned := Owned + 1;
               end if;
            end loop;
         end if;
      end loop;
      return Owned;
   end Owned_Bytes_Attributes;

   Ole_Compound_File       : constant := 16#117#;
   Ole_Signature           : constant String :=
     Character'Val (16#D0#) & Character'Val (16#CF#) & Character'Val (16#11#) & Character'Val (16#E0#)
     & Character'Val (16#A1#) & Character'Val (16#B1#) & Character'Val (16#1A#) & Character'Val (16#E1#);
   Ole_Sector              : constant := 512;
   Automation_Refnum_Class : constant := 16#af#;

   procedure Ole_Compound_Files (C : in out Context) is
      Nr    : U32;
      R     : constant Records.Row_Access := Records.Get (C, Nr);
      Files : U32 := 0;
      Owned : U32;
   begin
      for I in 0 .. Last (Nr) loop
         if Is_Bytes_Attribute (R (I), Ole_Compound_File) then
            Files := Files + 1;
            declare
               T : constant String := Text (C, (First => R (I).Value, Len => R (I).Extent));
            begin
               if T'Length mod Ole_Sector /= 0 or else T'Length < Ole_Signature'Length
                 or else T (T'First .. T'First + Ole_Signature'Length - 1) /= Ole_Signature
               then
                  Fail (C, T_Record, U32 (I), R (I).Extent'Image & " bytes that are no compound file");
               end if;
            end;
            Tally (C, U64 (R (I).Extent));
         end if;
      end loop;
      Owned := Owned_Bytes_Attributes (C, Heap_Panel, Automation_Refnum_Class, Ole_Compound_File);
      if Owned /= Files then
         Fail (C, T_Record, None, Owned'Image & " of" & Files'Image & " records 0x117 lie in a panel object of class 0xaf");
      end if;
   end Ole_Compound_Files;

   Xcontrol_Variant : constant := 16#17c#;
   Xcontrol_Class   : constant := 16#102#;
   Variant_Head     : constant := 8;
   Type_Head_Min    : constant := 4;

   function Be (T : String; At_Pos : Natural; Width : Positive) return U64 is
      V : U64 := 0;
   begin
      for I in 0 .. Width - 1 loop
         V := V * 256 + U64 (Character'Pos (T (T'First + At_Pos + I)));
      end loop;
      return V;
   end Be;

   function Variant_Type_Count (T : String) return U64 is
      Count : U64;
      At_Pos : Natural := Variant_Head;
      Len   : Natural;
   begin
      if T'Length < Variant_Head then
         return 0;
      end if;
      Count := Be (T, 4, 4);
      for I in 1 .. Count loop
         if T'Length - At_Pos < 2 then
            return 0;
         end if;
         Len := Natural (Be (T, At_Pos, 2));
         if Len < Type_Head_Min or else Len > T'Length - At_Pos then
            return 0;
         end if;
         At_Pos := At_Pos + Len;
      end loop;
      if Count = 0 or else T'Length - At_Pos < 4 or else Be (T, At_Pos, 2) /= 1 or else Be (T, At_Pos + 2, 2) /= Count - 1
      then
         return 0;
      end if;
      return Count;
   end Variant_Type_Count;

   procedure Xcontrol_Variants (C : in out Context) is
      Nr       : U32;
      R        : constant Records.Row_Access := Records.Get (C, Nr);
      Variants : U32 := 0;
      Owned    : U32;
      Count    : U64;
   begin
      for I in 0 .. Last (Nr) loop
         if Is_Bytes_Attribute (R (I), Xcontrol_Variant) then
            Variants := Variants + 1;
            Count := Variant_Type_Count (Text (C, (First => R (I).Value, Len => R (I).Extent)));
            if Count = 0 then
               Fail (C, T_Record, U32 (I), R (I).Extent'Image & " bytes that do not frame as a variant's types and top-level list");
            else
               Tally (C, Count);
            end if;
         end if;
      end loop;
      Owned := Owned_Bytes_Attributes (C, Heap_Panel, Xcontrol_Class, Xcontrol_Variant);
      if Owned /= Variants then
         Fail (C, T_Record, None, Owned'Image & " of" & Variants'Image & " records 0x17c lie in a panel object of class 0x102");
      end if;
   end Xcontrol_Variants;

   Dotnet_Type_Name       : constant := 16#23a#;
   Invoke_Parameter_Class : constant := 16#112#;
   Assembly_Version       : constant String := ", Version=";

   function Is_Type_Name (T : String) return Boolean is
     (T'Length >= 2 and then Character'Pos (T (T'Last)) = 0
      and then (for all I in T'First .. T'Last - 1 => Character'Pos (T (I)) in 16#20# .. 16#7e#)
      and then (for some I in T'First .. T'Last - Assembly_Version'Length + 1 =>
                  T (I .. I + Assembly_Version'Length - 1) = Assembly_Version));

   procedure Dotnet_Type_Names (C : in out Context) is
      Nr    : U32;
      R     : constant Records.Row_Access := Records.Get (C, Nr);
      Names : U32 := 0;
      Owned : U32;
   begin
      for I in 0 .. Last (Nr) loop
         if Is_Bytes_Attribute (R (I), Dotnet_Type_Name) then
            Names := Names + 1;
            if not Is_Type_Name (Text (C, (First => R (I).Value, Len => R (I).Extent))) then
               Fail (C, T_Record, U32 (I), R (I).Extent'Image
                     & " bytes that are no assembly-qualified type name ended by one zero byte");
            end if;
            Tally (C, Dotnet_Type_Name);
         end if;
      end loop;
      Owned := Owned_Bytes_Attributes (C, Heap_Diagram, Invoke_Parameter_Class, Dotnet_Type_Name);
      if Owned /= Names then
         Fail (C, T_Record, None, Owned'Image & " of" & Names'Image & " records 0x23a lie in a diagram object of class 0x112");
      end if;
   end Dotnet_Type_Names;

   Xnode_Terminal_Text  : constant := 16#8c#;
   Xnode_Terminal_Class : constant := 16#106#;
   Menu                 : constant := 16#fa#;
   Menu_Owner_Class     : constant := 16#68#;
   Menu_Root_At         : constant := 24;
   Menu_Root            : constant String :=
     Character'Val (0) & Character'Val (0) & Character'Val (0) & Character'Val (8)
     & "Menu Bar";

   function Owned_Opcodes (C : Context; Heap : U8; Class : U16; Id : U32) return U32 is
      N     : U32;
      O     : constant Objects.Row_Access := Objects.Get (C, N);
      Nr    : U32;
      R     : constant Records.Row_Access := Records.Get (C, Nr);
      It    : Own_Records;
      K     : U32;
      Owned : U32 := 0;
   begin
      for I in 0 .. Last (N) loop
         if O (I).Heap = Heap and then O (I).Class_Code = Class then
            It := Own (R, Nr, O (I));
            while Next (R, It, K) loop
               if Is_Opcode (R (Row_Index (K)), Id) then
                  Owned := Owned + 1;
               end if;
            end loop;
         end if;
      end loop;
      return Owned;
   end Owned_Opcodes;

   function Printable (T : String) return Boolean is (for all Ch of T => Character'Pos (Ch) in 16#20# .. 16#7e#);

   function Holds_Menu_Root (T : String) return Boolean is
     (T'Length >= Menu_Root_At + Menu_Root'Length
      and then T (T'First + Menu_Root_At .. T'First + Menu_Root_At + Menu_Root'Length - 1) = Menu_Root);

   procedure Xnode_Texts_And_Menus (C : in out Context) is
      Nr    : U32;
      R     : constant Records.Row_Access := Records.Get (C, Nr);
      Texts : U32 := 0;
      Menus : U32 := 0;
      Owned : U32;
   begin
      for I in 0 .. Last (Nr) loop
         if Is_Opcode (R (I), Xnode_Terminal_Text) then
            Texts := Texts + 1;
            if not Printable (Text (C, (First => R (I).Value, Len => R (I).Extent))) then
               Fail (C, T_Record, U32 (I), R (I).Extent'Image & " bytes that are not printable ASCII");
            end if;
            Tally (C, Xnode_Terminal_Text);
         elsif Is_Opcode (R (I), Menu) then
            Menus := Menus + 1;
            if not Holds_Menu_Root (Text (C, (First => R (I).Value, Len => R (I).Extent))) then
               Fail (C, T_Record, U32 (I), R (I).Extent'Image & " bytes without the root item at offset 24");
            end if;
            Tally (C, Menu);
         end if;
      end loop;
      Owned := Owned_Opcodes (C, Heap_Diagram, Xnode_Terminal_Class, Xnode_Terminal_Text);
      if Owned /= Texts then
         Fail (C, T_Record, None, Owned'Image & " of" & Texts'Image
               & " records 0x8c lie in a diagram object of class 0x106");
      end if;
      Owned := Owned_Opcodes (C, Heap_Panel, Menu_Owner_Class, Menu);
      if Owned /= Menus then
         Fail (C, T_Record, None, Owned'Image & " of" & Menus'Image
               & " records 0xfa lie in a panel object of class 0x68");
      end if;
   end Xnode_Texts_And_Menus;

   Plot_Image_List : constant := 16#242#;
   Entry_Group     : constant := 16#19#;
   Graph_Class     : constant := 16#5e#;

   type Slot_Ids is array (Positive range <>) of U16;

   Plot_Image_Slots : constant Slot_Ids := [16#1f#, 16#20#, 16#21#];

   function Plot_Image_Slots_Hold (C : in out Context; R : Records.Row_Access; Entry_Row : U32) return Boolean is
      Nt : U32;
      T  : constant Object_Texts.Row_Access := Object_Texts.Get (C, Nt);
      J  : U32 := Entry_Row + 1;
      N  : Natural := 0;
   begin
      while J < R (Row_Index (Entry_Row)).Scope_End loop
         N := N + 1;
         if N > Plot_Image_Slots'Length or else R (Row_Index (J)).Id /= Plot_Image_Slots (N) then
            return False;
         end if;
         if R (Row_Index (J)).Shape = Code (Counted) and then Has (R (Row_Index (J)).Form, Opcode) then
            Tally (C, U64 (R (Row_Index (J)).Id));
            for I in 0 .. Last (Nt) loop
               if T (I).Text.Len /= 0 and then T (I).Text.First = R (Row_Index (J)).Value then
                  return False;
               end if;
            end loop;
         elsif R (Row_Index (J)).Shape /= Code (Number) or else Has (R (Row_Index (J)).Form, Opcode) then
            return False;
         end if;
         J := R (Row_Index (J)).Scope_End;
      end loop;
      return N = Plot_Image_Slots'Length;
   end Plot_Image_Slots_Hold;

   procedure Plot_Image_Lists (C : in out Context) is
      N     : U32;
      O     : constant Objects.Row_Access := Objects.Get (C, N);
      Nr    : U32;
      R     : constant Records.Row_Access := Records.Get (C, Nr);
      It    : Own_Records;
      K, J  : U32;
      Lists : U32 := 0;
      Owned : U32 := 0;
   begin
      for I in 0 .. Last (Nr) loop
         if R (I).Shape = Code (List) and then R (I).Id = Plot_Image_List then
            Lists := Lists + 1;
            J := U32 (I) + 1;
            while J < R (I).Scope_End loop
               if R (Row_Index (J)).Shape /= Code (List) or else R (Row_Index (J)).Id /= Entry_Group
                 or else not Plot_Image_Slots_Hold (C, R, J)
               then
                  Fail (C, T_Record, J, "an entry of list 0x242 that does not hold the slots 0x1f, 0x20 and 0x21");
               end if;
               J := R (Row_Index (J)).Scope_End;
            end loop;
         end if;
      end loop;
      for I in 0 .. Last (N) loop
         if O (I).Heap = Heap_Panel and then O (I).Class_Code = Graph_Class then
            It := Own (R, Nr, O (I));
            while Next (R, It, K) loop
               if R (Row_Index (K)).Shape = Code (List) and then R (Row_Index (K)).Id = Plot_Image_List then
                  Owned := Owned + 1;
               end if;
            end loop;
         end if;
      end loop;
      if Owned /= Lists then
         Fail (C, T_Record, None, Owned'Image & " of" & Lists'Image & " lists 0x242 lie in a panel object of class 0x5e");
      end if;
   end Plot_Image_Lists;

   procedure Heap_Type_Indices_In_Run (C : in out Context) is
      Nh     : U32;
      H      : constant Heap_Type_Rows.Row_Access := Heap_Type_Rows.Get (C, Nh);
      Run    : U32 := None;
      N      : U32;
      O      : constant Objects.Row_Access := Objects.Get (C, N);
      Nr     : U32;
      R      : constant Records.Row_Access := Records.Get (C, Nr);
      It     : Own_Records;
      K      : U32;
      Lowest : U32 := None;
   begin
      Index_Catalogue;
      for I in 0 .. Last (Nh) loop
         if H (I).Form = Heap_Types_Compact then
            Run := H (I).A;
         end if;
      end loop;
      if Run = None then
         return;
      end if;
      for I in 0 .. Last (N) loop
         It := Own (R, Nr, O (I));
         while Next (R, It, K) loop
            if Is_Attribute (R (Row_Index (K)), Type_Desc_Index) then
               Tally (C, U64 (O (I).Heap));
               Lowest := U32'Min (Lowest, R (Row_Index (K)).Value);
               if R (Row_Index (K)).Value = 0 or else R (Row_Index (K)).Value > Run then
                  Fail (C, T_Record, K, "object" & I'Image & " names heap type" & R (Row_Index (K)).Value'Image & " of"
                        & Run'Image);
               end if;
            end if;
         end loop;
      end loop;
      if Lowest /= None and then Lowest /= 1 then
         Fail (C, T_Object, None, "the lowest heap type index is" & Lowest'Image & ", not 1");
      end if;
   end Heap_Type_Indices_In_Run;

   type Xnode_Image is (Image, No_Attribute, No_Image);

   Xnode_Image_Names : constant String := "image,no_attribute,no_image,";

   Dsim : constant String := "DSIM";

   Sign_Bit : constant := 2 ** 31;
   Word_Span : constant := 2 ** 32;

   function Signed (V : U32) return Lw.I32 is
     (if V >= Sign_Bit then Lw.I32 (Long_Long_Integer (V) - Word_Span) else Lw.I32 (V));

   procedure Xnodes_Drawn_From_Images (C : in out Context) is
      No, Nr, Ns, Ni, Nn : U32;
      O       : constant Objects.Row_Access := Objects.Get (C, No);
      R       : constant Records.Row_Access := Records.Get (C, Nr);
      S       : constant Sections.Row_Access := Sections.Get (C, Ns);
      Im      : constant Images.Row_Access := Images.Get (C, Ni);
      N       : constant Nodes.Row_Access := Nodes.Get (C, Nn);
      Node_Of : array (0 .. Row_Index'Base (No)) of U32 := [others => None];
      It      : Own_Records;
      K       : U32;
      Want    : U32;
      Found   : Xnode_Image;
   begin
      Index_Catalogue;
      for I in 0 .. Last (Nn) loop
         Node_Of (Row_Index'Base (N (I).Object)) := U32 (I);
      end loop;
      for I in 0 .. Last (No) loop
         if O (I).Heap = Heap_Diagram and then U32 (O (I).Class_Code) = Xnode_Class then
            Want := None;
            Found := No_Attribute;
            It := Own (R, Nr, O (I));
            while Next (R, It, K) loop
               if R (Row_Index (K)).Shape = Code (Number) and then Is_Attribute (R (Row_Index (K)), Image_Res_Id) then
                  Found := No_Image;
                  for M in 0 .. Last (Ni) loop
                     if S (Row_Index (Im (M).Section)).Tag = Fourcc (Dsim)
                       and then S (Row_Index (Im (M).Section)).Id = Signed (R (Row_Index (K)).Value)
                     then
                        Want := U32 (M);
                        Found := Image;
                        exit;
                     end if;
                  end loop;
                  exit;
               end if;
            end loop;
            Tally (C, Xnode_Image'Pos (Found));
            if Node_Of (I) = None then
               Fail (C, T_Object, U32 (I), "an XNode that is no node");
            elsif N (Row_Index (Node_Of (I))).Kind /= Node_Kind_Xnode or else N (Row_Index (Node_Of (I))).What /= Want
            then
               Fail (C, T_Node, Node_Of (I), "kind " & Img (U64 (N (Row_Index (Node_Of (I))).Kind)) & " what "
                     & Img (U64 (N (Row_Index (Node_Of (I))).What)) & "; its image is row " & Img (U64 (Want)));
            end if;
         end if;
      end loop;
      for I in 0 .. Last (Nn) loop
         if N (I).Kind = Node_Kind_Xnode
           and then (O (Row_Index (N (I).Object)).Heap /= Heap_Diagram
                     or else U32 (O (Row_Index (N (I).Object)).Class_Code) /= Xnode_Class)
         then
            Fail (C, T_Node, U32 (I), "an XNode node on an object of class "
                  & Hex (U64 (O (Row_Index (N (I).Object)).Class_Code)));
         end if;
      end loop;
   end Xnodes_Drawn_From_Images;

   function Under_Constant (O : Objects.Row_Access; R : U32) return Boolean is
      P : U32 := O (Row_Index (R)).Parent;
   begin
      while P /= None loop
         if O (Row_Index (P)).Heap = Heap_Diagram and then U32 (O (Row_Index (P)).Class_Code) = Constant_Class then
            return True;
         end if;
         P := O (Row_Index (P)).Parent;
      end loop;
      return False;
   end Under_Constant;

   function Blank (Text : String) return Boolean is
     (for all Ch of Text => Ch in ' ' | ASCII.HT | ASCII.LF | ASCII.VT | ASCII.FF | ASCII.CR);

   procedure Constant_Bodies_Beside_Labels (C : in out Context) is
      No, Nl, Nd : U32;
      O      : constant Objects.Row_Access := Objects.Get (C, No);
      L      : constant Labels.Row_Access := Labels.Get (C, Nl);
      D      : constant Draws.Row_Access := Draws.Get (C, Nd);
      Hidden : array (0 .. Row_Index'Base (No)) of Boolean := [others => False];
      Shown  : U32;
      K      : U32;
      B, T   : Object_Row;
      Left, Top, Right, Bottom : Lw.I32;
   begin
      Index_Catalogue;
      for I in 0 .. Last (Nl) loop
         if (L (I).Flags and Label_Hidden) /= 0 then
            Hidden (Row_Index'Base (L (I).Object)) := True;
         end if;
      end loop;
      for I in 0 .. Last (Nd) loop
         if D (I).Part = Part_Whole and then (D (I).Flags and Unwhole_Flags) = 0
           and then O (Row_Index (D (I).Object)).Has_Bounds /= 0 and then Under_Constant (O, D (I).Object)
         then
            Shown := None;
            K := D (I).Object + 1;
            while K < O (Row_Index (D (I).Object)).End_Of loop
               if O (Row_Index (K)).Heap = Heap_Diagram and then U32 (O (Row_Index (K)).Class_Code) = Text_Label_Class
                 and then (not Blank (Text (C, O (Row_Index (K)).Label)) or else O (Row_Index (K)).Short_Text /= 0)
               then
                  Shown := (if Hidden (Row_Index'Base (K)) then None else K);
                  exit;
               end if;
               K := O (Row_Index (K)).End_Of;
            end loop;
            if Shown /= None then
               B := O (Row_Index (D (I).Object));
               T := O (Row_Index (Shown));
               if T.Left >= B.Left and then T.Top >= B.Top and then T.Right <= B.Right and then T.Bottom <= B.Bottom then
                  Tally (C, 0);
                  Left := Lw.I32'Min (D (I).Left, T.Left);
                  Top := Lw.I32'Min (D (I).Top, T.Top);
                  Right := Lw.I32'Max (D (I).Right, T.Right);
                  Bottom := Lw.I32'Max (D (I).Bottom, T.Bottom);
                  if Left /= B.Left or else Top /= B.Top or else Right /= B.Right or else Bottom /= B.Bottom then
                     Fail (C, T_Draw, U32 (I), "drawn at " & Img (D (I).Left) & "," & Img (D (I).Top) & ","
                           & Img (D (I).Right) & "," & Img (D (I).Bottom) & " with its label at " & Img (T.Left) & ","
                           & Img (T.Top) & "," & Img (T.Right) & "," & Img (T.Bottom) & ", which together span "
                           & Img (Left) & "," & Img (Top) & "," & Img (Right) & "," & Img (Bottom)
                           & ", not its bounds " & Img (B.Left) & "," & Img (B.Top) & "," & Img (B.Right) & ","
                           & Img (B.Bottom));
                  end if;
               end if;
            end if;
         end if;
      end loop;
   end Constant_Bodies_Beside_Labels;

   procedure Labels_Owned (C : in out Context) is
      N  : U32;
      O  : constant Objects.Row_Access := Objects.Get (C, N);
      Nl : U32;
      L  : constant Labels.Row_Access := Labels.Get (C, Nl);
      Nr : U32;
      R  : constant Text_Runs.Row_Access := Text_Runs.Get (C, Nr);
      At_Run : U32;
   begin
      for I in 0 .. Last (Nl) loop
         if L (I).Owner /= None and then O (Row_Index (L (I).Object)).Heap /= O (Row_Index (L (I).Owner)).Heap then
            Fail (C, T_Label, U32 (I), "labels object" & L (I).Owner'Image & " of another heap");
         end if;
         for K in 1 .. Integer (L (I).Runs_Count) - 1 loop
            At_Run := L (I).Runs_First + U32 (K);
            if R (Row_Index (At_Run)).Start <= R (Row_Index (At_Run - 1)).Start then
               Fail (C, T_Text_Run, At_Run, "starts at" & R (Row_Index (At_Run)).Start'Image & " after a run at"
                     & R (Row_Index (At_Run - 1)).Start'Image);
            end if;
         end loop;
      end loop;
   end Labels_Owned;

   procedure Object_Texts_Contiguous (C : in out Context) is
      N    : U32;
      O    : constant Objects.Row_Access := Objects.Get (C, N);
      Nt   : U32;
      T    : constant Object_Texts.Row_Access := Object_Texts.Get (C, Nt);
      Seen : array (0 .. Row_Index'Base (N)) of Boolean := [others => False];
      pragma Unreferenced (O);
   begin
      for I in 0 .. Last (Nt) loop
         if I = 0 or else T (I - 1).Object /= T (I).Object then
            if Seen (Row_Index (T (I).Object)) then
               Fail (C, T_Object_Text, U32 (I), "the texts of object" & T (I).Object'Image & " resume");
            end if;
            Seen (Row_Index (T (I).Object)) := True;
         end if;
      end loop;
   end Object_Texts_Contiguous;

   Plot_Name_Kind : constant := 3;
   Delete_Byte    : constant := 16#7f#;

   Help_Kind : constant := 0;
   Tip_Kind  : constant := 1;

   procedure Help_Texts_Text (C : in out Context) is
      Nt : U32;
      T  : constant Object_Texts.Row_Access := Object_Texts.Get (C, Nt);
   begin
      for I in 0 .. Last (Nt) loop
         if T (I).Kind = Help_Kind or else T (I).Kind = Tip_Kind then
            declare
               B : constant String := Text (C, T (I).Text);
            begin
               if (for some Ch of B =>
                     Character'Pos (Ch) < First_Printable and then Ch not in ASCII.HT | ASCII.LF | ASCII.CR)
               then
                  Fail (C, T_Object_Text, U32 (I), "a help or tip of" & B'Length'Image & " bytes holds a control byte");
               end if;
            end;
         end if;
      end loop;
   end Help_Texts_Text;

   procedure Plot_Names_Text (C : in out Context) is
      Nt : U32;
      T  : constant Object_Texts.Row_Access := Object_Texts.Get (C, Nt);
   begin
      for I in 0 .. Last (Nt) loop
         if T (I).Kind = Plot_Name_Kind then
            declare
               B : constant String := Text (C, T (I).Text);
            begin
               if B'Length = 0 then
                  Fail (C, T_Object_Text, U32 (I), "an empty plot name");
               end if;
               if (for some Ch of B => Character'Pos (Ch) < First_Printable or else Character'Pos (Ch) = Delete_Byte) then
                  Fail (C, T_Object_Text, U32 (I), "a plot name of" & B'Length'Image & " bytes holds a control byte");
               end if;
            end;
         end if;
      end loop;
   end Plot_Names_Text;

   Typedef_Shape  : constant := 10;
   Array_Shape    : constant := 4;
   Cluster_Shape  : constant := 5;
   Function_Shape : constant := 6;
   Error_Flag     : constant := 1;
   Name_Part      : constant := 0;
   Path_Part      : constant := 1;
   Relative_Base  : constant := 1;

   procedure Type_Views_Resolve (C : in out Context) is
      Nt, Nv, Nm : U32;
      T          : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      V          : constant Views.Row_Access := Views.Get (C, Nv);
      M          : constant Members.Row_Access := Members.Get (C, Nm);
      Next       : U32 := 0;
      Row        : U32;
      Hops       : U32;
      pragma Unreferenced (M);
   begin
      if Nv /= Nt then
         Fail (C, T_Type_View, None, Nv'Image & " views of" & Nt'Image & " types");
      end if;
      for I in 0 .. Last (U32'Min (Nv, Nt)) loop
         if V (I).Members_First /= Next then
            Fail (C, T_Type_View, U32 (I), "members start at" & V (I).Members_First'Image & ", not" & Next'Image);
         end if;
         Next := V (I).Members_First + V (I).Members_Count;
         if V (I).Resolved >= Nt then
            Fail (C, T_Type_View, U32 (I), "resolved" & V (I).Resolved'Image & " of" & Nt'Image & " types");
         else
            Row := U32 (I);
            Hops := 0;
            while T (Row_Index (Row)).Shape = Typedef_Shape and then T (Row_Index (Row)).B < Nt and then Hops < Nt loop
               Row := T (Row_Index (Row)).B;
               Hops := Hops + 1;
            end loop;
            if Row /= V (I).Resolved then
               Fail (C, T_Type_View, U32 (I), "resolved" & V (I).Resolved'Image & ", the chain of bases ends at" & Row'Image);
            end if;
            declare
               R      : constant Type_Row := T (Row_Index (V (I).Resolved));
               Broken : constant Boolean := R.Shape = Typedef_Shape;
            begin
               if Broken and then R.B < Nt then
                  Fail (C, T_Type_View, U32 (I), "resolved" & V (I).Resolved'Image & " is a typedef whose base" & R.B'Image
                        & " is a type");
               end if;
               Tally (C, (if Broken then 2 elsif V (I).Resolved = U32 (I) then 0 else 1));
            end;
         end if;
      end loop;
      if Next /= Nm then
         Fail (C, T_Type_Member, Next, "members after the last view's run");
      end if;
   end Type_Views_Resolve;

   function Expect (P : Type_Pool_Row; Found : Boolean; Index : U32) return U32 is
     (if Found and then Index < P.Types_Count then P.Types_First + Index else None);

   procedure Type_View_Rows_In_Pool (C : in out Context) is
      Nt, Nv, Nm, Nw, Np : U32;
      T     : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      V     : constant Views.Row_Access := Views.Get (C, Nv);
      M     : constant Members.Row_Access := Members.Get (C, Nm);
      W     : constant Words.Row_Access := Words.Get (C, Nw);
      P     : constant Pools.Row_Access := Pools.Get (C, Np);
      Pool  : Type_Pool_Row;
      Found : Boolean;
      Want  : U32;
   begin
      if Nv /= Nt then
         return;
      end if;
      for I in 0 .. Last (Nv) loop
         declare
            R : constant Type_Row := T (Row_Index (V (I).Resolved));
         begin
            Found := False;
            for K in 0 .. Last (Np) loop
               if V (I).Resolved >= P (K).Types_First
                 and then U64 (V (I).Resolved - P (K).Types_First) < U64 (P (K).Types_Count) + U64 (P (K).Nested_Count)
               then
                  Pool := P (K);
                  Found := True;
                  exit;
               end if;
            end loop;
            if R.Shape = Array_Shape then
               if V (I).Element /= Expect (Pool, Found, R.A) then
                  Fail (C, T_Type_View, U32 (I), "element" & V (I).Element'Image & " where its pool names"
                        & Expect (Pool, Found, R.A)'Image);
               end if;
               Tally (C, (if V (I).Element = None then 1 else 0));
            elsif V (I).Element /= None then
               Fail (C, T_Type_View, U32 (I), "element" & V (I).Element'Image & " of a type of shape" & R.Shape'Image);
            end if;
            Want := (if R.Shape = Cluster_Shape or else R.Shape = Function_Shape then R.Words_Count else 0);
            if V (I).Members_Count /= Want then
               Fail (C, T_Type_View, U32 (I), V (I).Members_Count'Image & " members where its type holds" & Want'Image);
            else
               for K in 0 .. Integer (Want) - 1 loop
                  declare
                     Mt : constant U32 := M (Row_Index (V (I).Members_First + U32 (K))).Type_Of;
                     E  : constant U32 := Expect (Pool, Found, W (Row_Index (R.Words_First + U32 (K))).Value);
                  begin
                     if Mt /= E then
                        Fail (C, T_Type_Member, V (I).Members_First + U32 (K), "type" & Mt'Image & " where its pool names"
                              & E'Image);
                     end if;
                     Tally (C, (if Mt = None then 3 else 2));
                  end;
               end loop;
            end if;
         end;
      end loop;
   end Type_View_Rows_In_Pool;

   function Resolved_Code (T : Type_Rows.Row_Access; V : Views.Row_Access; Row : U32; Code : out U8) return Boolean is
   begin
      Code := 0;
      if Row = None then
         return False;
      end if;
      Code := T (Row_Index (V (Row_Index (Row)).Resolved)).Code;
      return True;
   end Resolved_Code;

   procedure Error_Clusters_Flagged (C : in out Context) is
      Nt, Nv, Nm : U32;
      T          : constant Type_Rows.Row_Access := Type_Rows.Get (C, Nt);
      V          : constant Views.Row_Access := Views.Get (C, Nv);
      M          : constant Members.Row_Access := Members.Get (C, Nm);
      function Is_Code (Row : U32; Want : Code_Byte; Also : Code_Byte) return Boolean is
         Code : U8;
      begin
         return Resolved_Code (T, V, Row, Code) and then Code in Code_Value (Want) | Code_Value (Also);
      end Is_Code;
   begin
      if Nv /= Nt then
         return;
      end if;
      for I in 0 .. Last (Nv) loop
         declare
            F       : constant Row_Index := Row_Index (V (I).Members_First);
            Shaped  : constant Boolean :=
              T (Row_Index (V (I).Resolved)).Code = Code_Value (Cluster_Code) and then V (I).Members_Count = 3
              and then Is_Code (M (F).Type_Of, Boolean_Code, Boolean_U16)
              and then Is_Code (M (F + 1).Type_Of, Lw.Types.I32, Lw.Types.I32)
              and then Is_Code (M (F + 2).Type_Of, String_Code, String_Code);
            Flagged : constant Boolean := (V (I).Flags and Error_Flag) /= 0;
         begin
            if Shaped /= Flagged then
               Fail (C, T_Type_View, U32 (I), "flagged " & Flagged'Image & " where the shape says " & Shaped'Image);
            end if;
            if Flagged then
               Tally (C, 0);
            end if;
         end;
      end loop;
   end Error_Clusters_Flagged;

   procedure Link_Paths_Name_Links (C : in out Context) is
      Nl, Np, Nq : U32;
      L          : constant Links.Row_Access := Links.Get (C, Nl);
      P          : constant Parts.Row_Access := Parts.Get (C, Np);
      Q          : constant Link_Paths.Row_Access := Link_Paths.Get (C, Nq);
      At_Row     : U32 := 0;
   begin
      for K in 0 .. Last (Nl) loop
         for J in 0 .. Integer (L (K).Parts_Count) - 1 loop
            declare
               Pr : constant U32 := L (K).Parts_First + U32 (J);
            begin
               if P (Row_Index (Pr)).Kind = Path_Part then
                  if At_Row >= Nq or else Q (Row_Index (At_Row)).Link /= U32 (K) or else Q (Row_Index (At_Row)).Part /= Pr then
                     Fail (C, T_Link, U32 (K), "path part" & Pr'Image & " has no link path row in its place");
                     return;
                  end if;
                  At_Row := At_Row + 1;
               end if;
            end;
         end loop;
      end loop;
      if At_Row /= Nq then
         Fail (C, T_Link_Path, At_Row, Nq'Image & " rows for" & At_Row'Image & " path parts");
      end if;
   end Link_Paths_Name_Links;

   procedure Link_Names_Name_Links (C : in out Context) is
      Nl, Np, Nn   : U32;
      L            : constant Links.Row_Access := Links.Get (C, Nl);
      P            : constant Parts.Row_Access := Parts.Get (C, Np);
      N            : constant Link_Names.Row_Access := Link_Names.Get (C, Nn);
      First, Count : U32;
   begin
      if Nn /= Nl then
         Fail (C, T_Link_Name, None, Nn'Image & " rows for" & Nl'Image & " links");
      end if;
      for K in 0 .. Last (U32'Min (Nn, Nl)) loop
         if N (K).Link /= U32 (K) then
            Fail (C, T_Link_Name, U32 (K), "names link" & N (K).Link'Image);
         end if;
         First := 0;
         Count := 0;
         for J in 0 .. Integer (L (K).Parts_Count) - 1 loop
            if P (Row_Index (L (K).Parts_First + U32 (J))).Kind = Name_Part then
               First := P (Row_Index (L (K).Parts_First + U32 (J))).Value;
               Count := P (Row_Index (L (K).Parts_First + U32 (J))).Extent;
               exit;
            end if;
         end loop;
         if N (K).Texts_Count /= Count or else (Count /= 0 and then N (K).Texts_First /= First) then
            Fail (C, T_Link_Name, U32 (K), "texts differ from its first name part");
         end if;
      end loop;
   end Link_Names_Name_Links;

   function Clean (B : String) return Boolean is
     (for all Ch of B => Character'Pos (Ch) >= Natural (First_Printable) and then Character'Pos (Ch) /= Delete_Byte);

   procedure Link_Names_Clean (C : in out Context) is
      Nn, Nt : U32;
      N      : constant Link_Names.Row_Access := Link_Names.Get (C, Nn);
      T      : constant Stored_Texts.Row_Access := Stored_Texts.Get (C, Nt);
   begin
      for I in 0 .. Last (Nn) loop
         for K in 0 .. Integer (N (I).Texts_Count) - 1 loop
            declare
               B : constant String := Text (C, T (Row_Index (N (I).Texts_First + U32 (K))).Content);
            begin
               if B'Length = 0 then
                  Fail (C, T_Link_Name, U32 (I), "part" & K'Image & " of the name is empty");
               end if;
               if not Clean (B) then
                  Fail (C, T_Link_Name, U32 (I), "part" & K'Image & " of the name holds a control byte");
               end if;
            end;
         end loop;
      end loop;
   end Link_Names_Clean;

   procedure Link_Paths_Clean (C : in out Context) is
      Np, Nt  : U32;
      P       : constant Link_Paths.Row_Access := Link_Paths.Get (C, Np);
      T       : constant Derived_Texts.Row_Access := Derived_Texts.Get (C, Nt);
      Leading : Boolean;
   begin
      for I in 0 .. Last (Np) loop
         Leading := P (I).Base = Relative_Base;
         for K in 0 .. Integer (P (I).Parts_Count) - 1 loop
            declare
               B : constant String := Text (C, T (Row_Index (P (I).Parts_First + U32 (K))).Content);
            begin
               Leading := Leading and then B'Length = 0;
               if B'Length = 0 and then not Leading then
                  Fail (C, T_Link_Path, U32 (I), "component" & K'Image & " of a path of base" & P (I).Base'Image
                        & " is empty");
               end if;
               if not Clean (B) then
                  Fail (C, T_Link_Path, U32 (I), "component" & K'Image & " of a path of base" & P (I).Base'Image
                        & " holds a control byte");
               end if;
            end;
         end loop;
      end loop;
   end Link_Paths_Clean;

   procedure Summary_Names_Roots (C : in out Context) is
      Ns, N : U32;
      S     : constant Summaries.Row_Access := Summaries.Get (C, Ns);
      O     : constant Objects.Row_Access := Objects.Get (C, N);
   begin
      if Ns /= 1 then
         Fail (C, T_Summary, None, Ns'Image & " rows");
         return;
      end if;
      if S (0).Diagram /= None
        and then (O (Row_Index (S (0).Diagram)).Parent /= None or else O (Row_Index (S (0).Diagram)).Heap /= Heap_Diagram)
      then
         Fail (C, T_Summary, 0, "diagram" & S (0).Diagram'Image & " is not a diagram root");
      end if;
      if S (0).Panel /= None
        and then (O (Row_Index (S (0).Panel)).Parent /= None or else O (Row_Index (S (0).Panel)).Heap /= Heap_Panel)
      then
         Fail (C, T_Summary, 0, "panel" & S (0).Panel'Image & " is not a panel root");
      end if;
   end Summary_Names_Roots;

   Encoding_Count : constant := 6;

   procedure Encoding_By_Basis (C : in out Context) is
      Ns : U32;
      S  : constant Summaries.Row_Access := Summaries.Get (C, Ns);
   begin
      for I in 0 .. Last (Ns) loop
         Tally (C, U64 (S (I).Text_Encoding_Basis) * Encoding_Count + U64 (S (I).Text_Encoding));
      end loop;
   end Encoding_By_Basis;

   Encoding_Names : constant String :=
     "ascii windows_1252,ascii shift_jis,ascii gbk,ascii big5,ascii euc_kr,ascii utf_8,region windows" &
     "_1252,region shift_jis,region gbk,region big5,region euc_kr,region utf_8,platform windows_1252," &
     "platform shift_jis,platform gbk,platform big5,platform euc_kr,platform utf_8,font windows_1252,font shift_jis,font gbk,font big5,font euc_kr,font utf_8,detected windows_1252,detected shift_jis,detected gbk,detected big5,detected euc_kr,detected utf_8";

   function Tables (List : Table_List) return Table_List_Ref is (new Table_List'(List));

   function Catalogue_Laws return Law_List is
     [(Name => S ("type_codes_catalogued"),
       Statement => S ("every type code that occurs has a catalogue row of the same shape; the uncatalogued codes equal the pinned table"),
       Needs => Tables ([T_Type, T_Type_Code]), Check => Type_Codes_Catalogued'Access, Key => Hex_Key,
       Pins => S (""), others => <>),
      (Name => S ("refnum_kinds_catalogued"),
       Statement => S ("every refnum kind and measure flavour that occurs is catalogued; the uncatalogued ones equal the pinned table"),
       Needs => Tables ([T_Type, T_Refnum_Kind, T_Measure_Flavour]), Check => Refnum_Kinds_Catalogued'Access,
       Key => Hex_Key, Pins => S ("0x23=24;0x25=3;0x26=1;0x27=14"), others => <>),
      (Name => S ("type_code_families"),
       Statement => S ("no catalogued type code of a known shape is of no family unless it is listed with the reason its family is not known, and no listed code has a family; the codes of no family equal the pinned table"),
       Needs => Tables ([T_Type_Code]), Finish => Type_Code_Families'Access, Key => Hex_Key,
       Pins => S ("0x51=1;0x54=1;0x5e=1;0x60=1;0x61=1;0x62=1;0x63=1;0x64=1;0x65=1;0x73=1;0x74=1;0x80=1;0x83=1;0xf2=1;0xff=1"),
       others => <>),
      (Name => S ("link_kinds_catalogued"),
       Statement => S ("every link kind that occurs is catalogued; the uncatalogued kinds equal the pinned table"),
       Needs => Tables ([T_Link, T_Link_Kind]), Check => Link_Kinds_Catalogued'Access, Key => Fourcc_Key, Pins => S (""),
       others => <>),
      (Name => S ("opaque_by_tag"),
       Statement => S ("the number of sections of each tag left opaque equals the pinned table"),
       Needs => Tables ([T_Section, T_Tag]), Check => Opaque_By_Tag'Access, Key => Fourcc_Key,
       Pins => S (Pins_Opaque_By_Tag), others => <>),
      (Name => S ("uncatalogued_records"),
       Statement => S ("the number of records whose id the catalogue lacks for its id space equals the pinned table"),
       Needs => Tables ([T_Record, T_Attribute]), Check => Uncatalogued_Records'Access, Key => Enum_Key,
       Key_Enum => S ("lw_id_space"),
       Pins => S ("ids_attribute=108817;ids_opcode=1055;ids_reference=59977;ids_list=4693575"), others => <>),
      (Name => S ("uncatalogued_record_ids"),
       Statement => S ("the number of distinct ids the catalogue lacks, by id space, equals the pinned table"),
       Needs => Tables ([T_Record, T_Attribute]), Check => Uncatalogued_Record_Ids'Access,
       Finish => Uncatalogued_Record_Ids_Finish'Access, Key => Enum_Key, Key_Enum => S ("lw_id_space"),
       Pins => S ("ids_attribute=176;ids_opcode=13;ids_reference=37;ids_list=97"), others => <>),
      (Name => S ("colour_records_rgb"),
       Statement => S ("the colour records that are not 24-bit RGB values, by attribute id and high byte, equal the pinned table"),
       Needs => Tables ([T_Record, T_Attribute]), Check => Colour_Records_Rgb'Access, Key => Hex_Key,
       Pins => S (Pins_Colour_Records_Rgb), others => <>)];

   function Object_Laws return Law_List is
     [(Name => S ("classes_catalogued"),
       Statement => S ("every object class that occurs is catalogued for its heap; the uncatalogued ones equal the pinned table"),
       Needs => Tables ([T_Object, T_Class]), Check => Classes_Catalogued'Access, Key => Hex_Key,
       Pins => S ("0x189=9;0x18a=18"), others => <>),
      (Name => S ("catalogued_classes_occur"), Statement => S ("every named class of the catalogue occurs in some document"),
       Needs => Tables ([T_Object, T_Class]), Check => Classes_Occur'Access, Finish => Classes_Occur_Finish'Access,
       others => <>),
      (Name => S ("object_roles_follow_catalogue"),
       Statement => S ("an object of a class with a catalogued role has that role"),
       Needs => Tables ([T_Object, T_Class]), Check => Roles_Follow_Catalogue'Access, others => <>),
      (Name => S ("captions_label"),
       Statement => S ("an object whose first caption record holds text, bytes below 0x20 aside from tab, line feed and carriage return, has a label"),
       Needs => Tables ([T_Object, T_Record, T_Attribute]), Check => Captions_Label'Access, others => <>),
      (Name => S ("object_tree_nests"),
       Statement => S ("every object lies inside its parent, one level deeper, in the same heap, and is reached by stepping over its siblings"),
       Needs => Tables ([T_Object]), Check => Object_Tree_Nests'Access, others => <>),
      (Name => S ("object_ids_unique"), Statement => S ("no two objects of a document share an oid"),
       Needs => Tables ([T_Object]), Check => Object_Ids_Unique'Access, others => <>),
      (Name => S ("object_bounds_sane"), Statement => S ("every bounded object lies within 200000 of the origin"),
       Needs => Tables ([T_Object]), Check => Object_Bounds_Sane'Access, others => <>),
      (Name => S ("object_colors_rgb"), Statement => S ("every object colour is absent or a 24-bit RGB value"),
       Needs => Tables ([T_Object]), Check => Object_Colors_Rgb'Access, others => <>),
      (Name => S ("object_colours"),
       Statement => S ("the number of colours by heap, slot and whether the object is bounded equals the pinned table"),
       Needs => Tables ([T_Object]), Check => Object_Colours'Access, Key => Hex_Key,
       Pins => S ("0x0=69571;0x1=452570;0x3=245576;0x4=160;0x5=168654;0x7=6017;0x101=636531;0x103=603099" &
                  ";0x105=96978;0x107=1402"), others => <>),
      (Name => S ("objects_by_heap"), Statement => S ("the number of objects of each heap kind equals the pinned table"),
       Needs => Tables ([T_Object]), Check => Objects_By_Heap'Access, Key => Enum_Key, Key_Enum => S ("lw_heap_kind"),
       Pins => S ("heap_diagram=4544421;heap_panel=1609305"), others => <>),
      (Name => S ("references_resolve"),
       Statement => S ("every resolved reference names an object of its oid; the unresolved ones, by kind, equal the pinned table"),
       Needs => Tables ([T_Reference, T_Object]), Check => References_Resolve'Access, Key => Hex_Key,
       Pins => S ("0x19=2507"), others => <>),
      (Name => S ("signal_kinds_u16"), Statement => S ("the lastSignalKind of every wire fits 16 bits"),
       Needs => Tables ([T_Object, T_Record, T_Attribute]), Check => Signal_Kinds_U16'Access, others => <>),
      (Name => S ("signal_kind_bits_clear"), Statement => S ("the lastSignalKind of every wire has bits 12 and 13 clear"),
       Needs => Tables ([T_Object, T_Record, T_Attribute]), Check => Signal_Kind_Bits_Clear'Access, others => <>),
      (Name => S ("eight_byte_list_entries"),
       Statement => S ("every bytes record directly inside a list 0x1ea, 0x220, 0x221 or 0x222 holds eight bytes"),
       Needs => Tables ([T_Record]), Check => Eight_Byte_List_Entries'Access, others => <>),
      (Name => S ("ring_value_lists_in_rings"),
       Statement => S ("every list 0x1ea is a record of an enum or ring object of its own"),
       Needs => Tables ([T_Record, T_Object]), Check => Ring_Value_Lists_In_Rings'Access, others => <>),
      (Name => S ("ole_compound_files"),
       Statement => S ("every bytes record of attribute 0x117 is a compound file, its signature D0 CF 11 E0 A1 B1 1A E1 and a whole number of 512-byte sectors, and a record of a panel object of class 0xaf of its own; those of each length equal the pinned table"),
       Needs => Tables ([T_Record, T_Object]), Check => Ole_Compound_Files'Access, Pins => S ("2560=2;3584=2"),
       others => <>),
      (Name => S ("xcontrol_variants"),
       Statement => S ("every bytes record of attribute 0x17c is a record of a panel object of class 0x102 of its own and begins as a flattened variant: a version word, a u32 count of types, that many types each led by a u16 length of at least 4, and a top-level list of one type, the last, as a u16 1 and a u16 count - 1; those of each type count equal the pinned table"),
       Needs => Tables ([T_Record, T_Object]), Check => Xcontrol_Variants'Access,
       Pins => S ("4=1;5=2;6=2;7=2;8=1;10=2;11=1;15=2;22=2;35=3;45=1"), others => <>),
      (Name => S ("dotnet_type_names"),
       Statement => S ("every bytes record of attribute 0x23a is a record of a diagram object of class 0x112 of its own and is printable ASCII ended by one zero byte that holds ', Version=': an assembly-qualified .NET type name; their number equals the pinned table"),
       Needs => Tables ([T_Record, T_Object]), Check => Dotnet_Type_Names'Access, Key => Hex_Key, Pins => S ("0x23a=195"),
       others => <>),
      (Name => S ("xnode_texts_and_menus"),
       Statement => S ("every bytes record of opcode 0x8c is a record of a diagram object of class 0x106 of its own and is printable ASCII; every bytes record of opcode 0xfa is a record of a panel object of class 0x68 of its own and holds at offset 24 the big-endian length 8 and the text 'Menu Bar'; their number by opcode equals the pinned table"),
       Needs => Tables ([T_Record, T_Object]), Check => Xnode_Texts_And_Menus'Access, Key => Hex_Key,
       Pins => S ("0x8c=985;0xfa=31"), others => <>),
      (Name => S ("plot_image_lists"),
       Statement => S ("every list 0x242 is a record of a panel object of class 0x5e of its own, and each of its entries holds three records, 0x1f, 0x20 and 0x21 in that order, each a number or a bytes record under an opcode, none of them an object text; the bytes records of each id equal the pinned table"),
       Needs => Tables ([T_Record, T_Object, T_Object_Text]), Check => Plot_Image_Lists'Access, Key => Hex_Key,
       Pins => S ("0x1f=4;0x20=2;0x21=2"), others => <>),
      (Name => S ("c_heap_streams_frame"),
       Statement => S ("the stream of every c heap reads to its end as heap records whose items tagged 0xfd hold no oid and whose items tagged 0xf8 hold nothing, each scope it opens closed in it"),
       Needs => Tables ([T_C_Heap]), Check => C_Heap_Streams_Frame'Access, others => <>),
      (Name => S ("c_heap_values_counted"),
       Statement => S ("a c heap holds one value per item tagged 0xfd and four per record of no value bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164"),
       Needs => Tables ([T_C_Heap]), Check => C_Heap_Values_Counted'Access, others => <>),
      (Name => S ("const_values_on_constants"),
       Statement => S ("a diagram object holds a constValue record only if it is a constant, and at most one"),
       Needs => Tables ([T_Object, T_Record, T_Attribute, T_Class]), Check => Const_Values_On_Constants'Access,
       others => <>),
      (Name => S ("heap_type_indices_in_run"),
       Statement => S ("the heap type indices objects hold run from 1 to at most the count the compact DTHP gives; how many objects of each heap hold one equals the pinned table"),
       Needs => Tables ([T_Object, T_Record, T_Attribute, T_Heap_Types]), Check => Heap_Type_Indices_In_Run'Access,
       Key => Enum_Key, Key_Enum => S ("lw_heap_kind"), Pins => S ("heap_diagram=1310741;heap_panel=241116"),
       others => <>)];

   function Text_Laws return Law_List is
     [(Name => S ("labels_owned"),
       Statement => S ("a label and what it labels are in one heap, and its runs start in ascending order"),
       Needs => Tables ([T_Label, T_Text_Run, T_Object]), Check => Labels_Owned'Access, others => <>),
      (Name => S ("plot_names_text"), Statement => S ("every plot name row is non-empty and holds no control byte"),
       Needs => Tables ([T_Object_Text]), Check => Plot_Names_Text'Access, others => <>),
      (Name => S ("help_texts_text"),
       Statement => S ("no help or tip row holds a byte below 0x20 aside from tab, line feed and carriage return"),
       Needs => Tables ([T_Object_Text]), Check => Help_Texts_Text'Access, others => <>),
      (Name => S ("object_texts_contiguous"), Statement => S ("the texts of one object are contiguous rows"),
       Needs => Tables ([T_Object_Text, T_Object]), Check => Object_Texts_Contiguous'Access, others => <>)];

   function View_Link_Laws return Law_List is
     [(Name => S ("type_views_resolve"),
       Statement => S ("there is one type view per type, their members are back to back, and each resolves to the end of its chain of typedef bases, a typedef only where the chain is broken; the views by how they resolve equal the pinned table"),
       Needs => Tables ([T_Type, T_Type_View]), Check => Type_Views_Resolve'Access, Key => Named_Key,
       Key_Enum => S ("own,through_typedef,broken_chain"), Pins => S ("own=738224;through_typedef=38846"),
       others => <>),
      (Name => S ("type_view_rows_in_pool"),
       Statement => S ("an array's element and the members of a cluster or connector pane are the rows of the resolved type's own pool its type indices name, LW_NONE where they name none, and no other view has either; the elements and members by whether they name a row equal the pinned table"),
       Needs => Tables ([T_Type, T_Type_View]), Check => Type_View_Rows_In_Pool'Access, Key => Named_Key,
       Key_Enum => S ("element,element_none,member,member_none"), Pins => S ("element=44296;member=1552458"),
       others => <>),
      (Name => S ("error_clusters_flagged"),
       Statement => S ("a view is flagged an error cluster exactly when it resolves to a cluster of three members that resolve to a boolean, a 32-bit signed integer and a string, in that order; the flagged views equal the pinned count"),
       Needs => Tables ([T_Type, T_Type_View]), Check => Error_Clusters_Flagged'Access, Key => Hex_Key,
       Pins => S ("0x0=28623"), others => <>),
      (Name => S ("link_paths_name_links"),
       Statement => S ("there is one link path per path part of a link, in link and part order"),
       Needs => Tables ([T_Link, T_Link_Part, T_Link_Path]), Check => Link_Paths_Name_Links'Access, others => <>),
      (Name => S ("xnodes_drawn_from_images"),
       Statement => S ("every XNode of a diagram is a node of kind XNode whose `what` is the image of the DSIM section its imageResID attribute names, and no other object is; the XNodes by whether that image exists equal the pinned table"),
       Needs => Tables ([T_Object, T_Node]), Check => Xnodes_Drawn_From_Images'Access, Key => Named_Key,
       Key_Enum => S (Xnode_Image_Names), Pins => S ("image=133"), others => <>),
      (Name => S ("constant_bodies_beside_labels"),
       Statement => S ("an object under a constant whose shown label lies inside its bounds is drawn at a rectangle that with that label spans exactly those bounds; the number of such objects equals the pinned count"),
       Needs => Tables ([T_Object, T_Label, T_Draw]), Check => Constant_Bodies_Beside_Labels'Access, Key => Hex_Key,
       Pins => S ("0x0=4352"), others => <>),
      (Name => S ("link_names_name_links"),
       Statement => S ("there is one link name per link, in link order, holding the texts of its first name part, none when it has none"),
       Needs => Tables ([T_Link, T_Link_Part, T_Link_Name]), Check => Link_Names_Name_Links'Access, others => <>),
      (Name => S ("link_names_clean"),
       Statement => S ("every part of every link name is non-empty and holds no control byte"),
       Needs => Tables ([T_Link_Name, T_Text]), Check => Link_Names_Clean'Access, others => <>),
      (Name => S ("link_paths_clean"),
       Statement => S ("no component of a link path holds a control byte, and every component is non-empty except the leading components of a relative path"),
       Needs => Tables ([T_Link_Path, T_Derived_Text]), Check => Link_Paths_Clean'Access, Expect_Documents => 7,
       Expect_Violations => 16,
       Reason => S ("absolute paths whose first component, the volume, is empty: \Program Files\Pico Technology\SDK\lib\ps4000a.dll, the library of the NEXF links of PicoScope4000aLib in one repository, rooted at no named drive"),
       others => <>),
      (Name => S ("summary_names_roots"),
       Statement => S ("a document has one summary, whose diagram and panel are roots of their heaps"),
       Needs => Tables ([T_Summary, T_Object]), Check => Summary_Names_Roots'Access, others => <>),
      (Name => S ("text_encoding_by_basis"),
       Statement => S ("the number of documents whose summary says their texts are read in each code page, by what decides it (the region code of the saving version, the platform of the font table, a font name, else the bytes of the section names, stored texts, type labels, text blocks, library names, font names, version texts and object labels), equals the pinned table"),
       Needs => Tables ([T_Summary]), Check => Encoding_By_Basis'Access, Key => Named_Key, Key_Enum => S (Encoding_Names),
       Pins => S ("ascii windows_1252=8122;region windows_1252=20;region shift_jis=32;region gbk=1;region euc_kr=2" &
                  ";platform utf_8=84;font shift_jis=9;font gbk=1670;font big5=29;font euc_kr=3" &
                  ";detected windows_1252=231;detected shift_jis=2;detected gbk=12"), others => <>)];

end Derived_Laws;
