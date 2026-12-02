package body Lw.Images is

   function Section_Shaped (S : Store; I : Position) return Boolean is
     (Kind_Of (S (I)) = Section
      and then Count (S (I)) in Plain_Arity .. Named_Arity
      and then Is_Int (S (Child (S, I, Section_Part'Pos (Id))), Be32_Word)
      and then Is_Int (S (Child (S, I, Section_Part'Pos (Word16))), Be32_Word)
      and then
        (if Count (S (I)) = Named_Arity
         then
           Kind_Of (S (Child (S, I, Section_Part'Pos (Name)))) = Text
           and then Has_Pascal (S (Child (S, I, Section_Part'Pos (Name))))))
   with Pre => Linked (S) and then I in S'Range;

   function Order_Shaped (S : Store; R : Position; P : Order_Part) return Boolean is
     (Is_List (S (Part (S, R, P)))
      and then (Count (S (Part (S, R, P))) = 0 or else Count (S (Part (S, R, P))) = Section_Count (S, R))
      and then
        (for all J in 0 .. Count (S (Part (S, R, P))) - 1 =>
           Is_Int (S (Child (S, Part (S, R, P), J)), Be32_Word)
           and then First (S (Child (S, Part (S, R, P), J))) < Section_Count (S, R)))
   with Pre => Rooted (S, R);

   function Shaped (S : Store; R : Position) return Boolean is
     (Rooted (S, R)
      and then Is_Int (S (Part (S, R, Format_Version)), Be16_Word)
      and then (for all P in Word_Part => Is_Int (S (Part (S, R, P)), Be32_Word))
      and then Is_List (S (Part (S, R, Sections)))
      and then Section_Count (S, R) >= 1
      and then
        (for all K in 0 .. Section_Count (S, R) - 1 => Section_Shaped (S, Child (S, Part (S, R, Sections), K)))
      and then Is_List (S (Part (S, R, Blocks)))
      and then Block_Count (S, R) >= 1
      and then
        (for all Bk in 0 .. Block_Count (S, R) - 1 =>
           Kind_Of (S (Child (S, Part (S, R, Blocks), Bk))) = Block
           and then Count (S (Child (S, Part (S, R, Blocks), Bk))) >= 1)
      and then Order_Shaped (S, R, Name_Order)
      and then Order_Shaped (S, R, Data_Order)
      and then
        (Is_Empty (S (Part (S, R, Info_Header)))
         or else
           (Kind_Of (S (Part (S, R, Info_Header))) = Typed_Array
            and then Count (S (Part (S, R, Info_Header))) = Header_Size))
      and then
        (Is_Empty (S (Part (S, R, Info_Pad)))
         or else (Is_Int (S (Part (S, R, Info_Pad)), Be32_Word) and then S (Part (S, R, Info_Pad)).A < Alignment))
      and then (Is_Empty (S (Part (S, R, Trailer))) or else Kind_Of (S (Part (S, R, Trailer))) = Opaque));

   function Section_Cell (S : Store; R : Position; K : Offset) return Position is
     (Child (S, Part (S, R, Sections), K));

   function Field (S : Store; R : Position; K : Offset; F : Section_Part) return Position is
     (Child (S, Section_Cell (S, R, K), Section_Part'Pos (F)));

   function Block_Cell (S : Store; R : Position; Bk : Offset) return Position is (Child (S, Part (S, R, Blocks), Bk));

   function Order_Of (S : Store; R : Position; P : Order_Part; J : Offset) return Offset is
     (if Count (S (Part (S, R, P))) = 0 then J else First (S (Child (S, Part (S, R, P), J))));

   function Data_At (S : Store; R : Position; J : Offset) return Offset is
     (if J = 0 then Header_Size
      else
        (declare
           Ends : constant Offset :=
             Sat (Sat (Data_At (S, R, J - 1), Word_Size), Content_Size (S, R, Order_Of (S, R, Data_Order, J - 1)));
         begin Sat (Ends, Gap (S, R, J - 1, Ends))));

   function Name_At (S : Store; R : Position; J : Offset) return Offset is
     (if J = 0 then 0 else Sat (Name_At (S, R, J - 1), Name_Length (S, R, Order_Of (S, R, Name_Order, J - 1))));

   function Before (S : Store; R : Position; Bk : Offset) return Offset is
     (if Bk = 0 then 0 else Sat (Before (S, R, Bk - 1), Count (S (Block_Cell (S, R, Bk - 1)))));

   procedure Lemma_Data_First (S : Store; R : Position) is null;

   procedure Lemma_Data_Step (S : Store; R : Position; J : Offset) is null;

   procedure Lemma_Name_First (S : Store; R : Position) is null;

   procedure Lemma_Name_Step (S : Store; R : Position; J : Offset) is null;

   procedure Lemma_Before_First (S : Store; R : Position) is null;

   procedure Lemma_Before_Step (S : Store; R : Position; Bk : Offset) is null;

   procedure Lemma_Layout (S : Store; R : Position) is null;

   function Header_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) return Boolean is
     (Header_Parts (S, Pool, R, B, At_Offset));

   procedure Lemma_Header_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) is null;

   procedure Lemma_Header_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) is null;

   function Section_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) return Boolean is
     (Section_Parts (S, Pool, R, B, J));

   procedure Lemma_Section_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) is null;

   procedure Lemma_Section_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) is null;

   function Data_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (Data_Parts (S, Pool, R, B));

   procedure Lemma_Data_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   procedure Lemma_Data_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   function Info_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (Info_Parts (S, Pool, R, B));

   procedure Lemma_Info_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   procedure Lemma_Info_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   function Entry_Image (S : Store; R : Position; B : Bytes; Bk : Offset) return Boolean is
     (Entry_Parts (S, R, B, Bk));

   procedure Lemma_Entry_Fold (S : Store; R : Position; B : Bytes; Bk : Offset) is null;

   procedure Lemma_Entry_Unfold (S : Store; R : Position; B : Bytes; Bk : Offset) is null;

   function Entries_Image (S : Store; R : Position; B : Bytes) return Boolean is (Entries_Parts (S, R, B));

   procedure Lemma_Entries_Fold (S : Store; R : Position; B : Bytes) is null;

   procedure Lemma_Entries_Unfold (S : Store; R : Position; B : Bytes) is null;

   procedure Lemma_Slot_Bounds (S : Store; R : Position; K : Offset) is
   begin
      pragma Assert (Name_At (S, R, Rank (S, R, Name_Order, K)) <= Name_At (S, R, Section_Count (S, R)));
      pragma Assert (Name_At (S, R, Section_Count (S, R)) <= Names_End (S, R));
      pragma Assert (Names_End (S, R) <= Image_End (S, R));
   end Lemma_Slot_Bounds;

   function Slot_Image (S : Store; R : Position; B : Bytes; K : Offset) return Boolean is (Slot_Parts (S, R, B, K));

   procedure Lemma_Slot_Fold (S : Store; R : Position; B : Bytes; K : Offset) is null;

   procedure Lemma_Slot_Unfold (S : Store; R : Position; B : Bytes; K : Offset) is null;

   function Descriptors_Image (S : Store; R : Position; B : Bytes) return Boolean is (Descriptors_Parts (S, R, B));

   procedure Lemma_Descriptors_Fold (S : Store; R : Position; B : Bytes) is null;

   procedure Lemma_Descriptors_Unfold (S : Store; R : Position; B : Bytes) is null;

   function Name_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) return Boolean is
     (Name_Parts (S, Pool, R, B, J));

   procedure Lemma_Name_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) is null;

   procedure Lemma_Name_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) is null;

   function Names_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is
     (Names_Parts (S, Pool, R, B));

   procedure Lemma_Names_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   procedure Lemma_Names_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   function Rank (S : Store; R : Position; P : Order_Part; K : Offset) return Offset is
      J : Offset := 0;
   begin
      while J < Section_Count (S, R) - 1 and then Order_Of (S, R, P, J) /= K loop
         pragma Loop_Invariant (for all Y in 0 .. J => Order_Of (S, R, P, Y) /= K);
         pragma Loop_Variant (Increases => J);
         J := J + 1;
      end loop;
      return J;
   end Rank;

end Lw.Images;
