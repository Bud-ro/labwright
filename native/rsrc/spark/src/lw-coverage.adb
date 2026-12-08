with Lw.Row_Places;     use Lw.Row_Places;
with Lw.Coverage_Fields; use Lw.Coverage_Fields;
with Lw.Heap_Format;     use Lw.Heap_Format;

package body Lw.Coverage is

   Depth_Limit : constant Natural := Table_Id'Pos (Table_Id'Last) + 1;

   function Plus (Sum : Length; More : Big) return Length is
     (if More < 0 then Sum elsif More >= Length'Last - Sum then Length'Last else Sum + More);

   function Pool_Undecoded (Pools : Pool_Array; Types : Type_Array; Head : Big) return Length with
     Pre => Pools'First = 0 and then Types'First = 0 and then Head in Pools'Range
   is
      P    : constant Type_Pool_Row := Pools (Head);
      Stop : constant Big := Big'Min (Big (P.Types_First) + Big (P.Types_Count), Types'Length);
      Sum  : Length := 0;
   begin
      for R in Big (P.Types_First) .. Stop - 1 loop
         Sum := Plus (Sum, Big (Types (R).Rest.Len));
      end loop;
      return Sum;
   end Pool_Undecoded;

   type Payload_Sums is record
      Unnamed : Length;
      Classed : Length;
   end record;

   type Payload is (Unnamed, Classed, Read);

   function Space_Of (Form : U8) return Id_Space is (if Has (Form, Opcode) then Opcode_Space else Attribute_Space);

   function Key_Of (Space : U16; Id : U16) return U32 is (U32 (Space) * U16_Modulus + U32 (Id));

   function Payload_Of (Attributes : Attribute_Row_Array; Space : Id_Space; Id : U16) return Payload with
     Pre => Attributes'First = 0
   is
      Key : constant U32 := Key_Of (Id_Space'Pos (Space), Id);
      Lo  : Big := 0;
      Hi  : Big := Attributes'Length;
      Mid : Big;
      A   : Attribute_Row;
   begin
      while Lo < Hi loop
         pragma Loop_Invariant (0 <= Lo and then Lo < Hi and then Hi <= Attributes'Length);
         pragma Loop_Variant (Decreases => Hi - Lo);
         Mid := Lo + (Hi - Lo) / 2;
         A := Attributes (Mid);
         if Key_Of (A.Space, A.Id) = Key then
            return (if A.Value in Value_Kind'Pos (Value_Unknown) | Value_Kind'Pos (Value_Number) then Classed else Read);
         elsif Key_Of (A.Space, A.Id) < Key then
            Lo := Mid + 1;
         else
            Hi := Mid;
         end if;
      end loop;
      return Unnamed;
   end Payload_Of;

   function Record_Payloads
     (Heaps : Heap_Array; Records : Record_Array; Attributes : Attribute_Row_Array; Head : Big) return Payload_Sums
   with
     Pre => Heaps'First = 0 and then Records'First = 0 and then Attributes'First = 0 and then Head in Heaps'Range
   is
      H    : constant Heap_Row := Heaps (Head);
      Stop : constant Big := Big'Min (Big (H.Records_First) + Big (H.Records_Count), Records'Length);
      R    : Record_Row;
      Sums : Payload_Sums := (Unnamed => 0, Classed => 0);
   begin
      for K in Big (H.Records_First) .. Stop - 1 loop
         R := Records (K);
         if R.Shape = Code (Counted) then
            case Payload_Of (Attributes, Space_Of (R.Form), R.Id) is
               when Unnamed => Sums.Unnamed := Plus (Sums.Unnamed, Big (R.Extent));
               when Classed => Sums.Classed := Plus (Sums.Classed, Big (R.Extent));
               when Read    => null;
            end case;
         end if;
      end loop;
      return Sums;
   end Record_Payloads;

   function Store_Sum
     (Store : Byte_Array;
      Where : Region_Map;
      Pools : Pool_Array;
      Types : Type_Array;
      Want  : Field_Kind;
      T     : Stored;
      Row   : Big;
      Depth : Natural)
      return Length
   is
      Image : Row_Image;
      F     : Coverage_Field;
      S     : Span;
      Sum   : Length := 0;
      Stop  : Big;
   begin
      if Depth > Depth_Limit or else Row not in 0 .. Count (Where, T) - 1 then
         return 0;
      end if;
      Image := Load (Store, Where, T, Row);
      for K in 1 .. Field_Count (T) loop
         F := Field_At (T, K);
         if Fits (Max_Row, Big (F.Offset), Span_Size) then
            S := Get_Span (Image, Big (F.Offset));
            if F.Kind = Want then
               Sum := Plus (Sum, Big (S.Len));
            elsif F.Kind /= Rows_Field then
               null;
            elsif F.Child = T_Type_Pool and then Want = Undecoded_Field then
               Stop := Big'Min (Big (S.First) + Big (S.Len), Pools'Length);
               for R in Big (S.First) .. Stop - 1 loop
                  Sum := Plus (Sum, Pool_Undecoded (Pools, Types, R));
               end loop;
            elsif F.Child in Stored and then Depth < Depth_Limit then
               Stop := Big'Min (Big (S.First) + Big (S.Len), Count (Where, F.Child));
               for R in Big (S.First) .. Stop - 1 loop
                  Sum := Plus (Sum, Store_Sum (Store, Where, Pools, Types, Want, F.Child, R, Depth + 1));
               end loop;
            end if;
         end if;
      end loop;
      return Sum;
   end Store_Sum;

   procedure Typed_Pass
     (Sections   : Section_Array;
      Opaques    : Opaque_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Pools      : Pool_Array;
      Types      : Type_Array;
      Heap_Types : Heap_Types_Array;
      Attributes : Attribute_Row_Array;
      Rows       : in out Coverage_Row_Array)
   is
      S       : Section_Row;
      Head    : Big;
      Sum     : Length;
      Payload : Payload_Sums;
   begin
      for R in Sections'Range loop
         S := Sections (R);
         Head := Big (S.Head);
         Sum := 0;
         Payload := (Unnamed => 0, Classed => 0);
         if S.Body_Table = Code (T_Opaque) and then Head < Opaques'Length then
            Sum := Big (Opaques (Head).Content.Len);
         elsif S.Body_Table = Code (T_Heap) and then Head < Heaps'Length then
            Payload := Record_Payloads (Heaps, Records, Attributes, Head);
            Sum := Plus (Big (Heaps (Head).Tail.Len), Payload.Unnamed);
         elsif S.Body_Table = Code (T_Type_Pool) and then Head < Pools'Length then
            Sum := Pool_Undecoded (Pools, Types, Head);
         elsif S.Body_Table = Code (T_Heap_Types) and then Head < Heap_Types'Length then
            Sum := Big (Heap_Types (Head).Rest.Len);
         end if;
         Rows (R).Undecoded := U32 (Sum);
         Rows (R).Classed := U32 (Payload.Classed);
      end loop;
   end Typed_Pass;

   procedure Store_Pass
     (Sections : Section_Array;
      Store    : Byte_Array;
      Where    : Region_Map;
      Pools    : Pool_Array;
      Types    : Type_Array;
      Rows     : in out Coverage_Row_Array)
   is
      S : Section_Row;
   begin
      for R in Sections'Range loop
         S := Sections (R);
         if S.Body_Table in Code (Stored'First) .. Code (Stored'Last) then
            Rows (R).Undecoded :=
              U32 (Store_Sum (Store, Where, Pools, Types, Undecoded_Field, Table_Id'Val (S.Body_Table), Big (S.Head), 0));
            Rows (R).Classed :=
              U32 (Store_Sum (Store, Where, Pools, Types, Classed_Field, Table_Id'Val (S.Body_Table), Big (S.Head), 0));
         end if;
      end loop;
   end Store_Pass;

   procedure Finish_Pass (Sections : Section_Array; Inner : U64_Array; Payloads : U32_Array; Rows : in out Coverage_Row_Array)
   is
      Undecoded : U64;
      Classed   : U64;
      Left      : U32;
   begin
      for R in Sections'Range loop
         Undecoded := (if Sections (R).Body_Table = Code (T_File) then Inner (2 * R) else U64 (Rows (R).Undecoded));
         Classed := (if Sections (R).Body_Table = Code (T_File) then Inner (2 * R + 1) else U64 (Rows (R).Classed));
         Left := (if Undecoded < U64 (Payloads (R)) then Payloads (R) - U32 (Undecoded) else 0);
         Rows (R) := (Section => U32 (R), Bytes => Payloads (R), Undecoded => Payloads (R) - Left,
                      Classed => (if Classed < U64 (Left) then U32 (Classed) else Left));
      end loop;
   end Finish_Pass;

end Lw.Coverage;
