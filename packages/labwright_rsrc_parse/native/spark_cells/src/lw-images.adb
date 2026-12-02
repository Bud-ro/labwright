package body Lw.Images is

   function Data_At (S : Store; R : Position; J : Offset) return Offset is
     (if J = 0 then Header_Size
      else
        Align
          (Sat
             (Sat (Data_At (S, R, J - 1), Word_Size),
              Content_Size (S, R, Order_Of (S, R, Data_Order, J - 1)))));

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

   function Section_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) return Boolean is (Section_Parts (S, Pool, R, B, J));

   procedure Lemma_Section_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) is null;

   procedure Lemma_Section_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) is null;

   function Entry_Image (S : Store; R : Position; B : Bytes; Bk : Offset) return Boolean is (Entry_Parts (S, R, B, Bk));

   procedure Lemma_Entry_Fold (S : Store; R : Position; B : Bytes; Bk : Offset) is null;

   procedure Lemma_Entry_Unfold (S : Store; R : Position; B : Bytes; Bk : Offset) is null;

   function Name_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) return Boolean is (Name_Parts (S, Pool, R, B, J));

   procedure Lemma_Name_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) is null;

   procedure Lemma_Name_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; J : Offset) is null;

   function Header_Image (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) return Boolean is (Header_Parts (S, Pool, R, B, At_Offset));

   procedure Lemma_Header_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) is null;

   procedure Lemma_Header_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes; At_Offset : Offset) is null;

   function Data_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is (Data_Parts (S, Pool, R, B));

   procedure Lemma_Data_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   procedure Lemma_Data_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   function Info_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is (Info_Parts (S, Pool, R, B));

   procedure Lemma_Info_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   procedure Lemma_Info_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   function Entries_Image (S : Store; R : Position; B : Bytes) return Boolean is (Entries_Parts (S, R, B));

   procedure Lemma_Entries_Fold (S : Store; R : Position; B : Bytes) is null;

   procedure Lemma_Entries_Unfold (S : Store; R : Position; B : Bytes) is null;

   function Descriptors_Image (S : Store; R : Position; B : Bytes) return Boolean is (Descriptors_Parts (S, R, B));

   procedure Lemma_Descriptors_Fold (S : Store; R : Position; B : Bytes) is null;

   procedure Lemma_Descriptors_Unfold (S : Store; R : Position; B : Bytes) is null;

   function Names_Image (S : Store; Pool : Bytes; R : Position; B : Bytes) return Boolean is (Names_Parts (S, Pool, R, B));

   procedure Lemma_Names_Fold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   procedure Lemma_Names_Unfold (S : Store; Pool : Bytes; R : Position; B : Bytes) is null;

   procedure Lemma_Layout (S : Store; R : Position) is null;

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
