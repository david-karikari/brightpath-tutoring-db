package com.brightpath.dao;

import java.util.List;
import java.util.Optional;

/**
 * Create, read, update and delete for one entity type.
 *
 * @param <T> the entity type
 */
public interface CrudDao<T> {

    /** Inserts a new record and returns it with the id the database assigned. */
    T create(T entity);

    Optional<T> findById(long id);

    /** All records, ordered by id. */
    List<T> findAll();

    /** Saves the entity's current values. Returns false if no record has its id. */
    boolean update(T entity);

    /**
     * Deletes the record. Returns false if no record has the id.
     *
     * @throws RecordInUseException if other records still refer to it (its history must be kept)
     */
    boolean delete(long id);

    /** Marks the record inactive instead of deleting it. Returns false if no record has the id. */
    boolean deactivate(long id);
}
